# frozen_string_literal: true

module Busload
  # Adds .busload to every Active Record model, as Active Record does for
  # +preload+.
  module ModelMethods
    # Calls RelationMethods#busload on +all+.
    def busload(...)
      all.busload(...)
    end
  end
end
