# frozen_string_literal: true

module Busload
  # The writes in a Busload.buffer_writes block, sent as one statement, with a
  # CTE for each, when the block ends.
  class Buffer
    KEY = :busload_buffer

    def self.current
      ActiveSupport::IsolatedExecutionState[KEY]
    end

    def self.open
      raise Error, "Busload.buffer_writes blocks can't be nested" if current

      buffer = ActiveSupport::IsolatedExecutionState[KEY] = new
      begin
        result = yield
      ensure
        ActiveSupport::IsolatedExecutionState.delete(KEY)
      end
      buffer.flush
      result
    end

    def initialize
      @statements = []
      @after_flush = []
    end

    def insert_all(target, rows, **)
      return if rows.empty?

      relation = target.all
      relation.model.with_connection do |connection|
        insert_all = ActiveRecord::InsertAll.new(relation, connection, rows, **)
        add(relation.model, connection.build_insert_sql(ActiveRecord::InsertAll::Builder.new(insert_all)))
      end
    end

    def update_all(relation, updates)
      model = relation.model
      add(model, "UPDATE #{model.quoted_table_name} SET #{model.sanitize_sql_for_assignment(updates)} " \
                 "WHERE #{keys_in(relation)}")
    end

    def delete_all(relation)
      add(relation.model, "DELETE FROM #{relation.model.quoted_table_name} WHERE #{keys_in(relation)}")
    end

    def after_flush(&block)
      @after_flush << block
    end

    def flush
      @model&.with_connection { |connection| Adapters.for(connection).write_all(@statements) }
      @after_flush.each(&:call)
    end

    private

    def add(model, sql)
      @model ||= model
      @statements << sql
      nil
    end

    # Matching rows by key, as a subquery, keeps the relation's joins, order
    # and limit.
    def keys_in(relation)
      model = relation.model
      "#{model.quoted_table_name}.#{model.quoted_primary_key} IN (#{relation.reselect(model.primary_key).to_sql})"
    end
  end
end
