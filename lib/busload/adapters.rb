# frozen_string_literal: true

module Busload
  # Database-specific code: building and running Busload's statement.
  module Adapters # :nodoc: all
    def self.for(connection)
      if defined?(ActiveRecord::ConnectionAdapters::PostgreSQLAdapter) &&
         connection.is_a?(ActiveRecord::ConnectionAdapters::PostgreSQLAdapter)
        PostgreSQL.new(connection)
      else
        raise Error, "Busload does not support #{connection.adapter_name}"
      end
    end
  end
end
