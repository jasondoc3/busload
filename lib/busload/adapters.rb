# frozen_string_literal: true

module Busload
  # Database-specific code: building and running Busload's statement.
  module Adapters # :nodoc: all
    def self.for(connection)
      if defined?(ActiveRecord::ConnectionAdapters::PostgreSQLAdapter) &&
         connection.is_a?(ActiveRecord::ConnectionAdapters::PostgreSQLAdapter)
        PostgreSQL.new(connection)
      elsif defined?(ActiveRecord::ConnectionAdapters::Mysql2Adapter) &&
            connection.is_a?(ActiveRecord::ConnectionAdapters::Mysql2Adapter)
        MySQL.new(connection)
      else
        raise Error, "Busload does not support #{connection.adapter_name}"
      end
    end
  end
end
