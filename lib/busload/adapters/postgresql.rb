# frozen_string_literal: true

module Busload
  module Adapters # :nodoc: all
    # Builds and runs Busload's statement on PostgreSQL.
    class PostgreSQL < Base
      def select_all(ctes)
        columns = Array.new(ctes.size)
        records = Array.new(ctes.size) { [] }
        @connection.select_rows(statement_for(ctes), "Busload").each do |index, columns_json, record|
          record ? records[index] << record : columns[index] = columns_json
        end
        ctes.zip(columns, records).map do |cte, columns_json, cte_records|
          Decoder.new(cte).decode(columns_json, cte_records)
        end
      end

      # Statements sent together run in order, as one transaction.
      def write_all(statements)
        @connection.execute(statements.join(";\n"), "Busload Write All")
      end

      private

      # Each CTE is referenced twice, so Postgres materializes it and keeps its
      # order.
      def statement_for(ctes)
        names = ctes.map { |cte| @connection.quote_table_name(cte.name) }
        definitions = names.zip(ctes).map { |name, cte| "#{name} AS (#{cte.sql})" }
        selects = names.each_with_index.flat_map do |name, index|
          [
            "SELECT #{index}, (SELECT json_agg(k) FROM json_object_keys(" \
            "(SELECT row_to_json(t) FROM #{name} t LIMIT 1)) k)::text, NULL::text",
            "SELECT #{index}, NULL, row_to_json(t)::text FROM #{name} t"
          ]
        end

        "WITH #{definitions.join(", ")} #{selects.join(" UNION ALL ")}"
      end
    end
  end
end
