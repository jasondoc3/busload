# frozen_string_literal: true

require "json"
require "active_record"
require_relative "busload/version"
require_relative "busload/dialects/postgresql"
require_relative "busload/loader"
require_relative "busload/preload_batch"
require_relative "busload/relation"

module Busload
  class Error < StandardError; end
  class UnsupportedError < Error; end

  # Loads every relation in a single SQL statement and returns them, loaded,
  # in the order given. Preloads run afterwards, one statement per depth level
  # across all relations.
  #
  #   users, posts = Busload.load(User.active, Post.recent)
  def self.load(*relations)
    Loader.new(relations).load
  end

  def self.dialect_for(connection)
    case connection.adapter_name
    when "PostgreSQL" then Dialects::PostgreSQL
    else raise UnsupportedError, "Busload does not support the #{connection.adapter_name} adapter"
    end
  end
end

ActiveSupport.on_load(:active_record) do
  ActiveRecord::Relation.prepend(Busload::Relation)
end
