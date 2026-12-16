# frozen_string_literal: true

module Busload
  class Load # :nodoc: all
    # An association to preload, and the preloads under it.
    Preload = Data.define(:name, :children) do
      # Parses Active Record's +preload+ arguments.
      def self.parse(associations)
        case associations
        when Hash  then associations.map { |name, nested| new(name.to_sym, parse(nested)) }
        when Array then merge(associations.flat_map { |nested| parse(nested) })
        else [new(associations.to_sym, [])]
        end
      end

      def self.merge(preloads)
        preloads.group_by(&:name).map { |name, same| new(name, merge(same.flat_map(&:children))) }
      end

      # As an argument to Active Record's +preload+.
      def argument
        children.empty? ? name : { name => children.map(&:argument) }
      end
    end
  end
end
