# frozen_string_literal: true

require "pg"

module Busload
  module Adapters
    # Builds and runs Busload's statement on PostgreSQL.
    class PostgreSQL < Base
      def select_all(ctes)
        row = @connection.select_rows(statement_for(ctes), "Busload").first
        row.each_slice(2).map { |records_json, columns_json| result_from(records_json, columns_json) }
      end

      # Data-modifying CTEs run whether or not the statement selects from them.
      def write_all(statements)
        ctes = statements.each_with_index.map { |sql, index| "busload_#{index} AS (#{sql})" }
        @connection.exec_query("WITH #{ctes.join(", ")} SELECT 1", "Busload")
      end

      private

      # Rows come back in record text format, so values arrive as the strings
      # the adapter normally receives.
      def statement_for(ctes)
        ctes = ctes.transform_keys { |name| @connection.quote_table_name(name) }
        definitions = ctes.map { |name, sql| "#{name} AS (#{sql})" }
        columns = ctes.keys.flat_map do |name|
          [
            "(SELECT json_agg(t::text) FROM #{name} t)::text",
            "(SELECT json_agg(k) FROM json_object_keys((SELECT row_to_json(t) FROM #{name} t LIMIT 1)) k)::text"
          ]
        end

        "WITH #{definitions.join(", ")} SELECT #{columns.join(", ")}"
      end

      def result_from(records_json, columns_json)
        return ActiveRecord::Result.empty unless records_json

        decoder = PG::TextDecoder::Record.new
        rows = JSON.parse(records_json).map { |record| decoder.decode(record) }
        ActiveRecord::Result.new(JSON.parse(columns_json), rows)
      end
    end
  end
end
