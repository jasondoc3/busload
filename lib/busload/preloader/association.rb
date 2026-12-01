# frozen_string_literal: true

module Busload
  class Preloader
    # One association of a model to preload, built on Active Record's preloader
    # for one association.
    class Association # :nodoc:
      attr_reader :reflection

      def initialize(model, name, scope = nil)
        @model = model
        @reflection = model.reflect_on_association(name)
        @scope = scope
      end

      # Why Busload can't load the association in SQL, or nil when it can.
      def reason
        if reflection.nil? then "there's no such association"
        elsif reflection.polymorphic? then "it's polymorphic"
        elsif reflection.through_reflection? then "it goes through another association"
        elsif reflection.scope&.arity.to_i.positive? then "its scope depends on the owner"
        elsif reflection.join_foreign_key.is_a?(Array) then "it has a composite key"
        end
      end

      # The association's records whose key is in +keys+: a list of values, or
      # an Arel subquery.
      def relation_for(keys)
        key = reflection.klass.arel_table[reflection.join_primary_key]
        preloader([@model.allocate]).scope.where(key.in(keys))
      end

      # Active Record's preloader for this association on +owners+. Busload
      # links each loaded record to its owner with +set_inverse+ while
      # instantiating it, then attaches the records with +load_records+ and
      # +run+.
      def preloader(owners)
        ActiveRecord::Associations::Preloader::Association.new(reflection.klass, owners, reflection, @scope, nil, true)
      end
    end
  end
end
