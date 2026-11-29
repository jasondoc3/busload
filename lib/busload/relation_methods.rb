# frozen_string_literal: true

module Busload
  # Adds #busload to every Active Record relation.
  module RelationMethods
    # Loads the relation with +associations+ preloaded, along with any preloads
    # it already has, in a single SQL statement, and returns it loaded.
    #
    #   User.active.busload(posts: :comments)
    def busload(*associations)
      relation = associations.empty? ? self : preload(*associations)
      Busload.load(relation).first
    end
  end
end
