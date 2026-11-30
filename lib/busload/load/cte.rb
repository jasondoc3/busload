# frozen_string_literal: true

module Busload
  class Load
    # One CTE in a busload's statement. A CTE with an owner loads one of the
    # owner's associations:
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
      end

      def model
        relation.model
      end

      def records
        relation.to_a
      end

      def preload_scope
        ActiveRecord::Relation::StrictLoadingScope if relation.strict_loading_value
      end

      def cte_for(reflection)
        scope = preloader_for(reflection, [model.allocate], preload_scope).scope
        CTE.new(scope.where(keys_in(reflection)), "#{name}/#{reflection.name}", owner: self, reflection:)
      end

      # Owners load before their associations, so the owner's records are ready.
      def load(result)
        records = instantiate(result)
        apply_relation_options(records)
        load_relation(records)
        load_proxy(records) if @proxy
        attach_to_owner(records) if @owner
      end

      private

      def keys_in(reflection)
        table = Arel::Table.new(name)
        key = reflection.klass.arel_table[reflection.join_primary_key]
        key.in(table.project(table[reflection.join_foreign_key]))
      end

      def preloader_for(reflection, owners, scope)
        ActiveRecord::Associations::Preloader::Association.new(reflection.klass, owners, reflection, scope, nil, true)
      end

      def attach_to_owner(records)
        preloader = preloader_for(@reflection, @owner.records, @owner.preload_scope)
        records.each { |record| preloader.set_inverse(record) }
        preloader.load_records(records)
        preloader.run
      end

      # Built and aliased the same way as the one behind to_sql, so the column
      # aliases match.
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

      # Relation#load_records is protected.
      def load_relation(records)
        relation.send(:load_records, records)
      end

      def load_proxy(records)
        @proxy.proxy_association.target = records
        @proxy.proxy_association.loaded!
      end
    end
  end
end
