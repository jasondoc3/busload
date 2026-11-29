# frozen_string_literal: true

module Busload
  # The CTEs a busload's statement loads, and the preloads left for Active
  # Record to run afterwards.
  class Plan
    # An association to preload, and the preloads under it.
    Preload = Data.define(:name, :children) do
      # As an argument to Active Record's +preload+.
      def argument
        children.empty? ? name : { name => children.map(&:argument) }
      end
    end

    def initialize(relations)
      ensure_same_database(relations)
      @ctes = []
      @deferred = {}

      relations.each_with_index do |relation, index|
        add(CTE.new(relation, "busload_#{index}"))
      end
    end

    def run
      @ctes.first.model.with_connection do |connection|
        ensure_names_fit(connection)
        results = Adapters.for(connection).select_all(@ctes.to_h { |cte| [cte.name, cte.sql] })
        @ctes.zip(results) { |cte, result| cte.load(result) }
      end

      run_deferred
    end

    private

    def ensure_same_database(relations)
      return if relations.map { |relation| relation.model.connection_pool }.uniq.one?

      raise Error, "Busload can only combine relations that use the same database"
    end

    def add(cte, nested = [])
      @ctes << cte
      merge_preloads(preloads_for(cte.relation) + nested).each { |preload| add_preload(cte, preload) }
    end

    def add_preload(owner, preload)
      reflection = owner.model.reflect_on_association(preload.name)
      reason = owner_reason(owner) || association_reason(reflection)
      return defer(owner, preload, reason) if reason

      add(owner.cte_for(reflection), preload.children)
    end

    def defer(owner, preload, reason)
      owner.model.logger&.debug { "Busload: #{owner.model.name}##{preload.name} loads separately: #{reason}" }
      (@deferred[owner] ||= []) << preload
    end

    # Child CTEs select their keys from the owner's CTE by column name.
    def owner_reason(owner)
      if owner.relation.eager_loading? then "its owner is eager loaded"
      elsif owner.relation.select_values.any? then "its owner has a custom select"
      end
    end

    def association_reason(reflection)
      if reflection.nil? then "there's no such association"
      elsif reflection.polymorphic? then "it's polymorphic"
      elsif reflection.through_reflection? then "it goes through another association"
      elsif reflection.scope&.arity.to_i.positive? then "its scope depends on the owner"
      elsif reflection.join_foreign_key.is_a?(Array) then "it has a composite key"
      end
    end

    # Databases cut off long names, which could make two CTEs share one.
    def ensure_names_fit(connection)
      too_long = @ctes.find { |cte| cte.name.bytesize > connection.max_identifier_length }
      raise Error, "Busload's CTE name #{too_long.name} is too long; preload fewer levels deep" if too_long
    end

    # Includes that become a JOIN load with the relation, not as preloads.
    def preloads_for(relation)
      return [] if relation.skip_preloading_value

      associations = relation.preload_values
      associations += relation.includes_values unless relation.eager_loading?
      parse_preloads(associations)
    end

    def parse_preloads(associations)
      case associations
      when Hash  then associations.map { |name, nested| Preload.new(name.to_sym, parse_preloads(nested)) }
      when Array then merge_preloads(associations.flat_map { |nested| parse_preloads(nested) })
      else [Preload.new(associations.to_sym, [])]
      end
    end

    def merge_preloads(preloads)
      preloads.group_by(&:name).map { |name, same| Preload.new(name, merge_preloads(same.flat_map(&:children))) }
    end

    def run_deferred
      @deferred.each do |cte, preloads|
        ActiveRecord::Associations::Preloader.new(
          records: cte.records, associations: preloads.map(&:argument), scope: cte.preload_scope
        ).call
      end
    end
  end
end
