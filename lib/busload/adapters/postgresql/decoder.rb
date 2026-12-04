# frozen_string_literal: true

module Busload
  module Adapters # :nodoc: all
    class PostgreSQL < Base
      # Decodes a CTE's rows from JSON into an ActiveRecord::Result. JSON can't
      # tell a json column from a text one, so each json value is handed over
      # as Active Record's own parse would leave it: floats as Float, and a
      # bare string as JSON, so it isn't parsed again.
      class Decoder
        def initialize(cte)
          @cte = cte
        end

        def decode(columns_json, records)
          return ActiveRecord::Result.empty if records.empty?

          columns = JSON.parse(columns_json)
          indexes = @cte.json_columns.filter_map { |name| columns.index(name) }
          rows = records.map do |record|
            row = JSON.parse(record, decimal_class: BigDecimal).values_at(*columns)
            row.each_with_index.map { |value, i| indexes.include?(i) ? json(value) : value }
          end
          ActiveRecord::Result.new(columns, rows)
        end

        private

        def json(value)
          value.is_a?(String) ? value.to_json : floats(value)
        end

        def floats(value)
          case value
          when BigDecimal then value.to_f
          when Array then value.map { |item| floats(item) }
          when Hash then value.transform_values { |item| floats(item) }
          else value
          end
        end
      end
    end
  end
end
