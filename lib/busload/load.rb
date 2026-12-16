# frozen_string_literal: true

module Busload
  # The CTEs a busload's statement loads, and the preloads left for Active
  # Record to run afterwards.
  class Load # :nodoc: all
    # An association to preload, and the preloads under it.
    Preload = Data.define(:name, :children) do
      # As an argument to Active Record's +preload+.
      def argument
        children.empty? ? name : { name => children.map(&:argument) }
      end
    end

    # A relation at the top of the statement. +preloader+, when given, is
    # Active Record's preloader that attaches the records to owners already in
    # memory, as with Busload::Preloader.
    Root = Data.define(:relation, :preloader) do
      def initialize(relation:, preloader: nil)
        super
      end
    end

    def initialize(roots)
      ensure_same_database(roots.map(&:relation))
      @ctes = []
      @deferred = {}

      roots.each_with_index do |root, index|
        add(CTE.new(root.relation, "busload_#{index}", preloader: root.preloader))
      end
    end

    def run
      @ctes.first.model.with_connection do |connection|
        results = Adapters.for(connection).select_all(@ctes)
        @ctes.zip(results) { |cte, result| cte.load(result) }
      end

      run_deferred
    end

    # The records this loaded with every column, which Active Record can
    # reuse as they are.
    def complete_records
      @ctes.select(&:columns).flat_map(&:records)
    end

    private

    def ensure_same_database(relations)
      return if relations.map { |relation| relation.model.connection_pool }.uniq.one?

      raise Error, "Busload can only combine relations that use the same database"
    end

    def add(cte, nested = [])
      @ctes << cte
      preloads = merge_preloads(preloads_for(cte.relation) + nested)
      merge_preloads(preloads + through_hops(cte, preloads)).each { |preload| add_preload(cte, preload) }
    end

    # Merged with the other preloads, so each association loads once.
    def through_hops(cte, preloads)
      parse_preloads(preloads.flat_map do |preload|
        association = Preloader::Association.new(cte.model, preload.name, cte.preload_scope)
        association.hop_preloads(preload.children.map(&:argument))
      end)
    end

    def add_preload(owner, preload)
      association = Preloader::Association.new(owner.model, preload.name, owner.preload_scope)
      reason = owner_reason(owner) || association.reason
      return defer(owner, preload, association, reason) if reason

      add(owner.cte_for(association), preload.children)
    end

    def defer(owner, preload, association, reason)
      association.log_loads_separately(reason)
      (@deferred[owner] ||= []) << preload
    end

    # Child CTEs select their keys from the owner's CTE by column name.
    def owner_reason(owner)
      if owner.relation.eager_loading? then "its owner is eager loaded"
      elsif owner.relation.select_values.any? then "its owner has a custom select"
      end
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

    # One batch, so CTEs deferring the same association load it in one query.
    def run_deferred
      preloaders = @deferred.map do |cte, preloads|
        ActiveRecord::Associations::Preloader.new(
          records: cte.records, associations: preloads.map(&:argument), scope: cte.preload_scope
        )
      end
      available_records = complete_records + load_polymorphic_targets
      ActiveRecord::Associations::Preloader::Batch.new(preloaders, available_records:).call
    end

    # Loads what polymorphic belongs_to point to in one more statement.
    def load_polymorphic_targets
      roots = polymorphic_targets.roots(complete_records)
      return [] if roots.empty?

      load = Load.new(roots)
      load.run
      load.complete_records
    end

    def polymorphic_targets
      PolymorphicTargets.new.tap do |targets|
        @deferred.each do |cte, preloads|
          preloads.each do |preload|
            targets.add(cte.model, preload.name, cte.preload_scope, cte.records, preload.children.map(&:argument))
          end
        end
      end
    end
  end
end
