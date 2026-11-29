# frozen_string_literal: true

module Busload
  # Raised when relations can't be loaded together, such as relations from
  # different databases or on an unsupported adapter.
  class Error < StandardError; end
end
