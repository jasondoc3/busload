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
      merge_preloads(preloads_for(cte.relation) + nested).each { |preload| add_preload(cte, preload) }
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

    # A polymorphic belongs_to can't be a CTE, since each row names its own
    # table. Loads what its owners point to in one more statement, for Active
    # Record to attach without querying.
    def load_polymorphic_targets
      loaded_ids = complete_records.group_by { |record| record.class.base_class }
                                   .transform_values { |all| all.map(&:id) }
      roots = @deferred.flat_map do |cte, preloads|
        preloads.flat_map { |preload| polymorphic_roots(cte, preload, loaded_ids) }
      end
      return [] if roots.empty?

      load = Load.new(roots)
      load.run
      load.complete_records
    end

    def polymorphic_roots(cte, preload, loaded_ids)
      polymorphic_ids(cte, preload.name).filter_map do |model, ids|
        ids -= loaded_ids.fetch(model.base_class, [])
        polymorphic_root(cte, preload, model, ids) if ids.any?
      end
    end

    def polymorphic_root(cte, preload, model, ids)
      association = Preloader::Association.new(cte.model, preload.name, cte.preload_scope, model)
      Root.new(relation: association.relation_for(ids).preload(preload.children.map(&:argument)))
    end

    # Active Record only attaches available records to unscoped associations.
    def polymorphic_ids(cte, name)
      reflection = cte.model.reflect_on_association(name)
      return {} unless reflection&.polymorphic? && reflection.scope.nil?

      cte.records.group_by { |owner| owner.association(name).klass }.except(nil)
         .transform_values { |owners| owners.map { |owner| owner[reflection.foreign_key] } }
    end
  end
end
