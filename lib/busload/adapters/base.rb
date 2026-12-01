# frozen_string_literal: true

module Busload
  module Adapters # :nodoc: all
    # The base for every adapter.
    class Base
      def initialize(connection)
        @connection = connection
      end

      # Runs the CTEs (<tt>name => sql</tt>) as one statement and returns an
      # ActiveRecord::Result per CTE, in order. A CTE's SQL may select from
      # CTEs named before it.
      def select_all(_ctes)
        raise NoMethodError, "#{self.class} must implement select_all"
      end

      # Runs the write statements, in order, in one round trip.
      def write_all(_statements)
        raise NoMethodError, "#{self.class} must implement write_all"
      end
    end
  end
end
