# frozen_string_literal: true

module Busload
  # Database-specific code: building and running Busload's statement.
  module Adapters
    # Returns the adapter for +connection+, or raises Busload::Error when its
    # database isn't supported.
    def self.for(connection)
      case connection.adapter_name
      when "PostgreSQL" then PostgreSQL.new(connection)
      else raise Error, "Busload does not support #{connection.adapter_name}"
      end
    end
  end
end
