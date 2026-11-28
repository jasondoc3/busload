# frozen_string_literal: true

require "pg"

module Busload
  module Dialects
    module PostgreSQL
      # One CTE per query. The outer SELECT returns a single row with two
      # columns per query: its rows, each in Postgres' record text format
      # (so every value arrives as the same string the adapter would have
      # received), and its column names.
      #
      # Queries may refer to earlier queries by cte_name(index).
      def self.select_sql(sqls)
        ctes = sqls.each_with_index.map { |sql, i| "#{cte_name(i)} AS (#{sql})" }
        columns = sqls.each_index.flat_map do |i|
          [
            "(SELECT json_agg(t::text) FROM #{cte_name(i)} t)::text",
            "(SELECT json_agg(k) FROM json_object_keys((SELECT row_to_json(t) FROM #{cte_name(i)} t LIMIT 1)) k)::text"
          ]
        end
        "WITH #{ctes.join(", ")} SELECT #{columns.join(", ")}"
      end

      def self.cte_name(index)
        "busload_#{index}"
      end

      # Runs the queries as one statement and returns an ActiveRecord::Result
      # per query, in order.
      def self.select_all(connection, sqls)
        row = connection.select_rows(select_sql(sqls), "Busload Load").first
        decoder = PG::TextDecoder::Record.new
        row.each_slice(2).map do |records_json, columns_json|
          columns = columns_json ? JSON.parse(columns_json) : []
          rows = records_json ? JSON.parse(records_json).map { |record| decoder.decode(record) } : []
          ActiveRecord::Result.new(columns, rows)
        end
      end
    end
  end
end
