# frozen_string_literal: true

module Busload
  module Adapters # :nodoc: all
    class PostgreSQL < Base
      # One CTE's rows as they come back: its column names and one encoded
      # record per row.
      Rows = Data.define(:columns, :records)

      # Decodes Rows into an ActiveRecord::Result. Each record is a JSON array
      # of its columns' text, or record text (t::text) when the CTE's columns
      # aren't known.
      module Decoder
        module_function

        def decode(rows)
          return ActiveRecord::Result.empty if rows.records.empty?

          ActiveRecord::Result.new(rows.columns, values(rows.records))
        end

        def values(records)
          return records.map { |record| JSON.parse(record) } if records.first.start_with?("[")

          decoder = PG::TextDecoder::Record.new
          records.map { |record| decoder.decode(record) }
        end
      end
    end
  end
end
