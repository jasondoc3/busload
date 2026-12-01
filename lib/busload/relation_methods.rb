# frozen_string_literal: true

module Busload
  # Adds #busload to every Active Record relation.
  module RelationMethods
    # Preloads +associations+, like +preload+, and makes the relation load,
    # with every preload it has, in one query.
    #
    #   User.active.busload(posts: :comments).order(:name)
    def busload(*associations)
      raise ArgumentError, "The method .busload() must contain arguments." if associations.empty?

      preload(*associations).extending(Loading)
    end

    # Loads a relation through Busload.load.
    module Loading # :nodoc:
      def load(&)
        Busload.load(self) unless loaded?
        super
      end
    end
  end
end
