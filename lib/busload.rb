# frozen_string_literal: true

require "json"
require "active_record"
require_relative "busload/version"
require_relative "busload/errors"
require_relative "busload/adapters"
require_relative "busload/adapters/base"
require_relative "busload/adapters/postgresql"
require_relative "busload/preload"
require_relative "busload/cte"
require_relative "busload/association"
require_relative "busload/loader"
require_relative "busload/relation"

# Busload loads many Active Record relations, and their preloads, in a single
# SQL statement, with a CTE for each relation and preload.
module Busload
  # Loads every relation, and its preloads, in a single SQL statement and
  # returns them, loaded, in the order given.
  #
  #   users, posts = Busload.load(User.active.preload(:posts), Post.recent)
  def self.load(*relations)
    Loader.new(relations).load
  end
end

ActiveSupport.on_load(:active_record) do
  ActiveRecord::Relation.include(Busload::Relation)
end
