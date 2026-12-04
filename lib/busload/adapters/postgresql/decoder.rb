# frozen_string_literal: true

module Busload
  module Adapters # :nodoc: all
    class PostgreSQL < Base
      # One CTE's rows as they come back: its column names and one encoded
      # record per row.
      Rows = Data.define(:columns, :records)

      # Decodes Rows of JSON arrays of each column's text.
      module JSONDecoder
        module_function

        def decode(rows)
          return ActiveRecord::Result.empty if rows.records.empty?

          ActiveRecord::Result.new(rows.columns, rows.records.map { |record| JSON.parse(record) })
        end
      end

      # Decodes Rows of record text (t::text).
      module RecordDecoder
        module_function

        def decode(rows)
          return ActiveRecord::Result.empty if rows.records.empty?

          decoder = PG::TextDecoder::Record.new
          ActiveRecord::Result.new(rows.columns, rows.records.map { |record| decoder.decode(record) })
        end
      end
    end
  end
end
