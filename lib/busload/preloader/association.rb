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
        active_record([@model.allocate]).scope.where(key.in(keys))
      end

      def attach(owners, records)
        preloader = active_record(owners)
        records.each { |record| preloader.set_inverse(record) }
        preloader.load_records(records)
        preloader.run
      end

      private

      def active_record(owners)
        ActiveRecord::Associations::Preloader::Association.new(reflection.klass, owners, reflection, @scope, nil, true)
      end
    end
  end
end
