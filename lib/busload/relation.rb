# frozen_string_literal: true

module Busload
  # Adds #busload to every Active Record relation.
  module Relation
    # Loads this relation along with +others+ in a single SQL statement.
    #
    #   users, posts = User.active.busload(Post.recent)
    def busload(*others)
      Busload.load(self, *others)
    end
  end
end
