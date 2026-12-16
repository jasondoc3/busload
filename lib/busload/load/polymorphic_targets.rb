# frozen_string_literal: true

module Busload
  class Load # :nodoc: all
    # What polymorphic belongs_to point to, by target model across owners, so
    # each target loads once. A polymorphic belongs_to can't be a CTE, since
    # each row names its own table, so these load as roots for Active Record to
    # attach without querying.
    class PolymorphicTargets
      def initialize
        @targets = {}
      end

      def add(model, name, scope, owners, preloads)
        Preloader::Association.new(model, name, scope).polymorphic_keys(owners).each do |klass, ids|
          klass = klass.base_class
          target = @targets[[klass, scope, preloads]] ||= [Preloader::Association.new(model, name, scope, klass), []]
          target.last.concat(ids)
        end
      end

      # Leaves out the +loaded+ records.
      def roots(loaded = [])
        loaded = loaded.to_set { |record| [record.class.base_class, record.id] }
        @targets.filter_map do |(klass, _, preloads), (association, ids)|
          ids = ids.uniq.reject { |id| loaded.include?([klass, id]) }
          Root.new(relation: association.relation_for(ids).preload(preloads)) if ids.any?
        end
      end
    end
  end
end
