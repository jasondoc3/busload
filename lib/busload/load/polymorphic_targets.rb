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
          key = [klass.base_class, scope, preloads_for(klass, preloads)]
          target = @targets[key] ||= [Preloader::Association.new(model, name, scope, klass.base_class), []]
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

      private

      # Like Active Record, skips the ones +klass+ doesn't have.
      def preloads_for(klass, preloads)
        Array.wrap(preloads).flatten.filter_map do |preload|
          if preload.is_a?(Hash) then preload.select { |name, _| klass._reflect_on_association(name) }.presence
          elsif klass._reflect_on_association(preload) then preload
          end
        end
      end
    end
  end
end
