# frozen_string_literal: true

module Busload
  class Load # :nodoc: all
    # A CTE's rows arrive parsed from JSON, json and jsonb columns included.
    # This hands each json value to Active Record as its own parse would leave
    # it: floats as Float, and a bare string as JSON, so it isn't parsed again.
    class JSONColumns
      def initialize(relation, join_dependency)
        @relation = relation
        @join_dependency = join_dependency
      end

      def any?
        names.any?
      end

      def apply(result)
        indexes = names.filter_map { |name| result.columns.index(name) }
        rows = result.rows.map do |row|
          row.each_with_index.map { |item, i| indexes.include?(i) ? json(item) : item }
        end
        ActiveRecord::Result.new(result.columns, rows)
      end

      private

      def names
        @names ||= json_names(@relation.model) + eager_loaded_aliases
      end

      # Eager loaded columns are aliased t<table>_r<column>, by their order in
      # the join.
      def eager_loaded_aliases
        return [] unless @join_dependency

        @join_dependency.enum_for(:each).with_index.flat_map do |part, table|
          json = json_names(part.base_klass)
          part.column_names.each_with_index.filter_map { |name, column| "t#{table}_r#{column}" if json.include?(name) }
        end
      end

      def json_names(model)
        model.columns_hash.filter_map { |name, column| name if %i[json jsonb].include?(column.type) }
      end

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
