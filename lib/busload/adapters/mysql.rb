# frozen_string_literal: true

module Busload
  module Adapters # :nodoc: all
    # Builds and runs Busload's statement on MySQL.
    class MySQL < Base
      def select_all(ctes)
        ctes.zip(records_by_cte(ctes)).map do |cte, records|
          Decoder.decode(Rows.new(columns: cte.columns, records:))
        end
      end

      # Buffering writes needs MySQL's multi-statement support, which isn't
      # wired up yet.
      def write_all(_statements)
        raise Error, "Busload buffered writes are not supported on MySQL yet"
      end

      private

      # Each CTE's records, as JSON arrays of its columns' text, in CTE order.
      def records_by_cte(ctes)
        records = Array.new(ctes.size) { [] }
        @connection.query(statement_for(ctes), "Busload").each do |index, record|
          records[index] << record
        end
        records
      end

      # Each CTE is selected once, tagged with its index, so the rows come back
      # grouped by CTE in one statement.
      def statement_for(ctes)
        names = ctes.map { |cte| @connection.quote_table_name(cte.name) }
        definitions = names.zip(ctes).map { |name, cte| "#{name} AS (#{cte.sql})" }
        selects = names.zip(ctes).each_with_index.map do |(name, cte), index|
          "SELECT #{index}, #{record_sql(cte)} FROM #{name} t"
        end

        "WITH #{definitions.join(", ")} #{selects.join(" UNION ALL ")}"
      end

      # A record as a JSON array of its columns' text, so every CTE contributes
      # the same shape to the UNION ALL.
      def record_sql(cte)
        columns = cte.columns
        raise Error, "Busload can't load a relation with a custom select or from on MySQL" if columns.nil?

        texts = columns.map { |column| "CAST(t.#{@connection.quote_column_name(column)} AS CHAR)" }
        "JSON_ARRAY(#{texts.join(", ")})"
      end
    end
  end
end
