# frozen_string_literal: true

module Busload
  class Load # :nodoc: all
    # One CTE in a busload's statement. A CTE with an owner loads one of the
    # owner's associations:
    #
    #   SELECT posts.* FROM posts WHERE posts.user_id IN (SELECT id FROM "busload_0")
    class CTE
      attr_reader :relation, :name, :sql

      # +preloader+ attaches the records to their owners, for a CTE whose
      # owners are already loaded, as with Busload::Preloader.
      def initialize(relation, name, owner: nil, association: nil, preloader: nil)
        @proxy = relation if relation.is_a?(ActiveRecord::Associations::CollectionProxy)
        @relation = @proxy ? @proxy.scope : relation
        @name = name
        @owner = owner
        @association = association
        @preloader = preloader
        @children = 0
        @sql = @relation.to_sql
        @join_dependency = join_dependency if @relation.eager_loading?
      end

      def model
        relation.model
      end

      def records
        relation.to_a
      end

      # Eager loaded columns are aliased t<table>_r<column>, by their order in
      # the join.
      def json_columns
        return json_names(model) unless @join_dependency

        json_names(model) + @join_dependency.enum_for(:each).with_index.flat_map do |part, table|
          json = json_names(part.base_klass)
          part.column_names.each_with_index.filter_map { |name, column| "t#{table}_r#{column}" if json.include?(name) }
        end
      end

      def preload_scope
        ActiveRecord::Relation::StrictLoadingScope if relation.strict_loading_value
      end

      def cte_for(association)
        table = Arel::Table.new(name)
        relation = association.relation_for(table.project(table[association.reflection.join_foreign_key]))
        CTE.new(relation, "#{name}_#{@children += 1}", owner: self, association:)
      end

      def load(result)
        records = instantiate(result)
        apply_relation_options(records)
        load_relation(records)
        load_proxy(records) if @proxy
        attach(records) if preloader
      end

      private

      # Owners load before their associations, so the owner's records are ready.
      def preloader
        @preloader ||= @owner && @association.preloader(@owner.records)
      end

      def attach(records)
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

      def json_names(model)
        model.columns_hash.filter_map { |name, column| name if %i[json jsonb].include?(column.type) }
      end

      def instantiate(result)
        if @join_dependency
          @join_dependency.instantiate(result, relation.strict_loading_value) { |record| assign_inverse(record) }
        else
          result.map { |attributes| model.instantiate(attributes) { |record| assign_inverse(record) } }
        end
      end

      # Links the record to its owner before its callbacks run, as Active
      # Record does.
      def assign_inverse(record)
        if preloader
          preloader.set_inverse(record)
        elsif relation.is_a?(ActiveRecord::AssociationRelation)
          relation.proxy_association.set_inverse_instance_from_queries(record)
        end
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
