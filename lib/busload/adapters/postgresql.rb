# frozen_string_literal: true

module Busload
  module Adapters # :nodoc: all
    # Builds and runs Busload's statement on PostgreSQL.
    class PostgreSQL < Base
      def select_all(ctes)
        rows_by_cte(ctes).map { |rows| Decoder.decode(rows) }
      end

      # Statements sent together run in order, as one transaction.
      def write_all(statements)
        @connection.execute(statements.join(";\n"), "Busload Write All")
      end

      private

      # Each CTE's column names and records.
      def rows_by_cte(ctes)
        columns = Array.new(ctes.size)
        records = Array.new(ctes.size) { [] }
        @connection.select_rows(statement_for(ctes), "Busload").each do |index, columns_json, record|
          record ? records[index] << record : columns[index] = JSON.parse(columns_json)
        end
        columns.zip(records).map { |cte_columns, cte_records| Rows.new(columns: cte_columns, records: cte_records) }
      end

      # Each CTE is referenced twice, so Postgres materializes it and keeps its
      # order.
      def statement_for(ctes)
        names = ctes.map { |cte| @connection.quote_table_name(cte.name) }
        definitions = names.zip(ctes).map { |name, cte| "#{name} AS (#{cte.sql})" }
        selects = names.zip(ctes).each_with_index.flat_map do |(name, cte), index|
          [
            "SELECT #{index}, (SELECT COALESCE(json_agg(k), '[]') FROM json_object_keys(" \
            "(SELECT row_to_json(t) FROM #{name} t LIMIT 1)) k)::text, NULL::text",
            "SELECT #{index}, NULL, #{records_sql(name, cte.json_columns)}"
          ]
        end

        "WITH #{definitions.join(", ")} #{selects.join(" UNION ALL ")}"
      end

      # Each record as JSON, with json columns as the text a normal load
      # receives. OFFSET 0 keeps Postgres from building to_jsonb(t) once per
      # json column.
      def records_sql(name, json_columns)
        return "row_to_json(t)::text FROM #{name} t" if json_columns.empty?

        texts = json_columns.map { |column| "#{@connection.quote(column)}, (r -> #{@connection.quote(column)})::text" }
        "(r || jsonb_build_object(#{texts.join(", ")}))::text FROM (SELECT to_jsonb(t) AS r FROM #{name} t OFFSET 0) t"
      end
    end
  end
end
