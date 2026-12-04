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
        columns.zip(records).map { |columns_json, cte_records| result_from(columns_json, cte_records) }
      end

      # Statements sent together run in order, as one transaction.
      def write_all(statements)
        @connection.execute(statements.join(";\n"), "Busload Write All")
      end

      private

      # Each CTE is referenced twice, so Postgres materializes it and keeps its
      # order.
      def statement_for(ctes)
        ctes = ctes.transform_keys { |name| @connection.quote_table_name(name) }
        definitions = ctes.map { |name, sql| "#{name} AS (#{sql})" }
        selects = ctes.keys.each_with_index.flat_map do |name, index|
          [
            "SELECT #{index}, (SELECT json_agg(k) FROM json_object_keys(" \
            "(SELECT row_to_json(t) FROM #{name} t LIMIT 1)) k)::text, NULL::text",
            "SELECT #{index}, NULL, row_to_json(t)::text FROM #{name} t"
          ]
        end

        "WITH #{definitions.join(", ")} #{selects.join(" UNION ALL ")}"
      end

      def result_from(columns_json, records)
        return ActiveRecord::Result.empty if records.empty?

        columns = JSON.parse(columns_json)
        rows = records.map { |record| JSON.parse(record, decimal_class: BigDecimal).values_at(*columns) }
        ActiveRecord::Result.new(columns, rows)
      end
    end
  end
end
