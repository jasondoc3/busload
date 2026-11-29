# frozen_string_literal: true

module Busload
  # One CTE in a busload's statement: the relation it loads, its SQL, and
  # how to load the relation from its rows. A CTE with an owner loads one of
  # the owner's associations, selecting its keys from the owner's CTE:
  #
  #   SELECT posts.* FROM posts WHERE posts.user_id IN (SELECT id FROM "busload_0")
  class CTE
    attr_reader :relation, :name, :sql

    def initialize(relation, name, owner: nil, reflection: nil)
      @proxy = relation if relation.is_a?(ActiveRecord::Associations::CollectionProxy)
      @relation = @proxy ? @proxy.scope : relation
      @name = name
      @owner = owner
      @reflection = reflection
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

    def preloads
      return [] if relation.skip_preloading_value

      associations = relation.preload_values
      associations += relation.includes_values unless relation.eager_loading?
      Preload.list(associations)
    end

    def preload_scope
      ActiveRecord::Relation::StrictLoadingScope if relation.strict_loading_value
    end

    # Returns a CTE loading the association named +association_name+ for this
    # CTE's records, or nil when it can't be loaded in the statement.
    def cte_for(association_name)
      reflection = model.reflect_on_association(association_name)
      return unless preloadable? && plannable?(reflection)

      scope = preloader_for(reflection, [model.allocate], preload_scope).scope
      CTE.new(scope.where(keys_in(reflection)), "#{name}/#{association_name}", owner: self, reflection:)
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

    # Builds the records the way Relation#load does, minus preloading. Owners
    # load before their associations, so the owner's records are ready.
    def load(result)
      records = instantiate(result)
      apply_relation_options(records)
      load_relation(records)
      load_proxy(records) if @proxy
      attach_to_owner(records) if @owner
    end

    private

    # Associations select their keys from this CTE by column name.
    def preloadable?
      !relation.eager_loading? && relation.select_values.empty?
    end

    def plannable?(reflection)
      return false unless reflection
      return false if reflection.polymorphic? || reflection.through_reflection?

      !reflection.scope&.arity&.positive? && !reflection.join_foreign_key.is_a?(Array)
    end

    def keys_in(reflection)
      table = Arel::Table.new(name)
      key = reflection.klass.arel_table[reflection.join_primary_key]
      key.in(table.project(table[reflection.join_foreign_key]))
    end

    # Active Record's preloader for one association, used to build the
    # association's scope and to attach loaded records to their owners.
    def preloader_for(reflection, owners, scope)
      ActiveRecord::Associations::Preloader::Association.new(reflection.klass, owners, reflection, scope, nil, true)
    end

    def attach_to_owner(records)
      preloader = preloader_for(@reflection, @owner.records, @owner.preload_scope)
      records.each { |record| preloader.set_inverse(record) }
      preloader.load_records(records)
      preloader.run
    end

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
