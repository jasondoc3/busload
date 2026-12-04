# frozen_string_literal: true

module Busload
  module Adapters # :nodoc: all
    # Builds and runs Busload's statement on PostgreSQL.
    class PostgreSQL < Base
      def select_all(ctes)
        ctes.zip(*rows_by_cte(ctes)).map do |cte, columns, records|
          rows = Rows.new(columns: cte.columns || columns, records:)
          (cte.columns ? JSONDecoder : RecordDecoder).decode(rows)
        end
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
        [columns, records]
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
            "SELECT #{index}, NULL, #{record_sql(cte)} FROM #{name} t"
          ]
        end

        "WITH #{definitions.join(", ")} #{selects.join(" UNION ALL ")}"
      end

      def record_sql(cte)
        return "t::text" unless cte.columns

        texts = cte.columns.map { |column| "t.#{@connection.quote_column_name(column)}::text" }
        "array_to_json(ARRAY[#{texts.join(", ")}])::text"
      end
    end
  end
end
