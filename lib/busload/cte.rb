# frozen_string_literal: true

module Busload
  # One CTE in a busload's statement: the relation it loads, its SQL, and
  # how to load the relation from its rows.
  class CTE
    attr_reader :relation, :sql
    attr_accessor :name

    def initialize(relation)
      @proxy = relation if relation.is_a?(ActiveRecord::Associations::CollectionProxy)
      @relation = @proxy ? @proxy.scope : relation
      @sql = @relation.to_sql
      @join_dependency = join_dependency if @relation.eager_loading?
      @deferred_preloads = []
    end

    def model
      relation.model
    end

    def records
      relation.to_a
    end

    # Preloads select their keys from this CTE by column name.
    def preloadable?
      !relation.eager_loading? && relation.select_values.empty?
    end

    def preloads
      return [] if relation.skip_preloading_value

      associations = relation.preload_values
      associations += relation.includes_values unless relation.eager_loading?
      Preload.list(associations)
    end

    def preload_scope
      ActiveRecord::Relation::StrictLoadingScope if relation.strict_loading_value
    end

    # Leaves +preload+ for Active Record to run after the busload.
    def defer(preload)
      @deferred_preloads << preload
    end

    def run_deferred_preloads
      return if @deferred_preloads.empty?

      ActiveRecord::Associations::Preloader.new(
        records: records, associations: @deferred_preloads.map(&:argument), scope: preload_scope
      ).call
    end

    # Builds the records the way Relation#load does, minus preloading.
    def load(result)
      records = instantiate(result)
      apply_relation_options(records)
      load_relation(records)
      load_proxy(records) if @proxy
    end

    private

    # Turns the column-aliased rows of eager-load SQL back into records. Built
    # and aliased the same way as the one behind to_sql, so the aliases match.
    def join_dependency
      associations = relation.eager_load_values | relation.includes_values
      relation.construct_join_dependency(associations, Arel::Nodes::OuterJoin).tap do |join_dependency|
        join_dependency.apply_column_aliases(relation.spawn)
      end
    end

    def instantiate(result)
      if @join_dependency
        @join_dependency.instantiate(result, relation.strict_loading_value) { |record| assign_inverse(record) }
      else
        result.map { |attributes| model.instantiate(attributes) { |record| assign_inverse(record) } }
      end
    end

    def assign_inverse(record)
      return unless relation.is_a?(ActiveRecord::AssociationRelation)

      relation.proxy_association.set_inverse_instance_from_queries(record)
    end

    def apply_relation_options(records)
      records.each(&:readonly!) if relation.readonly_value
      return if relation.strict_loading_value.nil?

      records.each { |record| record.strict_loading!(relation.strict_loading_value) }
    end

    # Stores the records on the relation and marks it loaded, as Relation#load
    # does after querying. Relation#load_records is protected, hence +send+.
    def load_relation(records)
      relation.send(:load_records, records)
    end

    def load_proxy(records)
      @proxy.proxy_association.target = records
      @proxy.proxy_association.loaded!
    end
  end
end
