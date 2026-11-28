# frozen_string_literal: true

module Busload
  module Relation
    # Loads this relation along with +others+ in a single SQL statement.
    #
    #   users, posts = User.active.busload(Post.recent)
    def busload(*others)
      Busload.load(self, *others)
    end

    # Busload runs preloads itself, batched across every relation it loads.
    def preload_associations(records) # :nodoc:
      super unless @busload_deferring_preload
    end
  end
end
