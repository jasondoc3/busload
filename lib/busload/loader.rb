# frozen_string_literal: true

module Busload
  # Loads relations and their preloads in one statement.
  #
  # Every relation becomes a CTE. Every preloaded association becomes another
  # CTE that selects its keys from its owner's CTE:
  #
  #   WITH busload_0 AS (SELECT users.* FROM users LIMIT 10),
  #        busload_1 AS (SELECT posts.* FROM posts WHERE (posts.user_id) IN (SELECT id FROM busload_0))
  #
  # Associations that can't be planned up front (polymorphic belongs_to,
  # has_many :through, owner-dependent scopes, preloads under eager_load)
  # fall back to PreloadBatch afterwards, one statement per depth level.
  class Loader
    Preloader = ActiveRecord::Associations::Preloader

    # Stands in for the FutureResult that load_async would leave on a relation,
    # so Relation#load runs its normal instantiate path on our rows.
    PreloadedResult = Data.define(:result)

    # relation: what gets loaded. parent/reflection: set for preload nodes.
    Node = Struct.new(:relation, :sql, :join_dependency, :parent, :reflection, :preload_scope, :cte, keyword_init: true)

    def initialize(relations)
      @relations = relations
    end

    def load
      pending = @relations.reject(&:loaded?)
      return @relations if pending.empty?

      queries = pending.map { |relation| query_relation_for(relation) }
      check_same_database!(queries)

      queries.first.model.with_connection do |connection|
        @connection = connection
        @dialect = Busload.dialect_for(connection)
        @nodes = []
        @fallbacks = []

        queries.each { |query| add_root(query) }
        run
        @nodes.each { |node| associate(node) if node.parent }
        pending.zip(queries).each { |relation, query| hand_to_association(relation, query) }
      end

      preload_fallbacks
      @relations
    end

    private
      # Association proxies load through their association, not through
      # Relation#load, so we load their scope and hand the records over.
      def query_relation_for(relation)
        relation.is_a?(ActiveRecord::Associations::CollectionProxy) ? relation.scope : relation
      end

      def add_root(query)
        node = if query.null_relation?
          Node.new(relation: query)
        elsif query.eager_loading?
          query.send(:apply_join_dependency) do |relation, join_dependency|
            Node.new(relation: query, sql: join_dependency.apply_column_aliases(relation).to_sql, join_dependency: join_dependency)
          end
        else
          Node.new(relation: query, sql: query.to_sql)
        end

        add(node)
        add_preloads(node, {})
      end

      def add(node)
        node.cte = @dialect.cte_name(@nodes.size) if node.sql
        @nodes << node
      end

      # Plans the node's preloads: those passed down from its parent plus the
      # relation's own preload/includes values.
      def add_preloads(node, tree)
        relation = node.relation
        return if relation.skip_preloading_value

        own = relation.preload_values
        own += relation.includes_values unless relation.eager_loading?
        tree = merge_tree(tree, own)
        return if tree.empty?

        preload_scope = relation.strict_loading_value ? ActiveRecord::Relation::StrictLoadingScope : nil

        tree.each do |name, subtree|
          child = plan_child(node, name, preload_scope)
          if child
            add(child)
            add_preloads(child, subtree)
          else
            @fallbacks << [node, { name => subtree }, preload_scope]
          end
        end
      end

      def plan_child(parent, name, preload_scope)
        return unless parent.cte && !parent.join_dependency && parent.relation.select_values.empty?

        reflection = parent.relation.model._reflect_on_association(name)
        return unless plannable?(reflection)

        klass = reflection.klass
        # Rails builds the preload scope (association scope, STI and
        # polymorphic `as:` conditions) from the owner's class alone.
        scope = Preloader::Association.new(klass, [parent.relation.model.allocate], reflection, preload_scope, nil, true).scope

        child_keys = Array(reflection.join_primary_key(klass)).map { |column| "#{@connection.quote_table_name(klass.table_name)}.#{@connection.quote_column_name(column)}" }
        owner_keys = Array(reflection.join_foreign_key).map { |column| @connection.quote_column_name(column) }
        relation = scope.where(Arel.sql("(#{child_keys.join(", ")}) IN (SELECT #{owner_keys.join(", ")} FROM #{parent.cte})"))

        Node.new(relation: relation, sql: relation.to_sql, parent: parent, reflection: reflection, preload_scope: preload_scope)
      end

      def plannable?(reflection)
        reflection &&
          !reflection.polymorphic? &&
          !reflection.through_reflection? &&
          !(reflection.scope && reflection.scope.arity != 0)
      end

      def run
        sqls = @nodes.filter_map(&:sql)
        results = sqls.any? ? @dialect.select_all(@connection, sqls) : []

        @nodes.each do |node|
          load_relation(node, node.sql ? results.shift : ActiveRecord::Result.empty)
        end
      end

      def load_relation(node, result)
        relation = node.relation
        relation.instance_variable_set(:@_join_dependency, node.join_dependency) if node.join_dependency
        relation.instance_variable_set(:@future_result, PreloadedResult.new(result))
        relation.instance_variable_set(:@busload_deferring_preload, true)
        relation.load
      ensure
        relation.remove_instance_variable(:@busload_deferring_preload)
      end

      # Hands a preload node's records to its owners, the way Rails'
      # Preloader would after running its own query.
      def associate(node)
        owners = node.parent.relation.to_a
        return if owners.empty?

        loader = Preloader::Association.new(node.reflection.klass, owners, node.reflection, node.preload_scope, nil, true)
        records = node.relation.to_a
        records.each { |record| loader.set_inverse(record) }
        loader.load_records(records)
        loader.run
      end

      def hand_to_association(relation, query)
        return unless relation.is_a?(ActiveRecord::Associations::CollectionProxy)

        association = relation.proxy_association
        association.target = query.to_a
        association.loaded!
      end

      def preload_fallbacks
        preloaders = @fallbacks.filter_map do |node, tree, preload_scope|
          records = node.relation.to_a
          Preloader.new(records: records, associations: tree, scope: preload_scope) if records.any?
        end

        PreloadBatch.new(preloaders, available_records: []).call if preloaders.any?
      end

      # Normalizes preload arguments (symbols, strings, arrays, nested hashes)
      # into a nested hash of association names, merged into +tree+.
      def merge_tree(tree, specs)
        tree = tree.dup
        (specs.is_a?(Array) ? specs : [specs]).each do |spec|
          case spec
          when Hash
            spec.each { |name, nested| tree[name.to_sym] = merge_tree(tree[name.to_sym] || {}, nested) }
          when Array
            tree = merge_tree(tree, spec)
          else
            tree[spec.to_sym] ||= {}
          end
        end
        tree
      end

      def check_same_database!(queries)
        pools = queries.map { |query| query.model.connection_pool }.uniq
        raise Error, "Busload can only combine queries that use the same database" if pools.size > 1
      end
  end
end
