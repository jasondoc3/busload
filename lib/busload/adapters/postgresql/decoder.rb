# frozen_string_literal: true

module Busload
  module Adapters # :nodoc: all
    class PostgreSQL < Base
      # One CTE's rows as they come back: its column names and a JSON object
      # per record.
      Rows = Data.define(:columns, :records)

      # Decodes Rows into an ActiveRecord::Result.
      module Decoder
        module_function

        def decode(rows)
          return ActiveRecord::Result.empty if rows.records.empty?

          values = rows.records.map { |record| JSON.parse(record, decimal_class: BigDecimal).values_at(*rows.columns) }
          ActiveRecord::Result.new(rows.columns, values)
        end
      end
    end
  end
end
