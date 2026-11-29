# frozen_string_literal: true

module Busload
  # An association to preload, and the preloads under it.
  Preload = Data.define(:name, :children) do
    # Builds preloads from anything +preload+ and +includes+ accept: symbols,
    # strings, arrays and nested hashes.
    #
    #   Busload::Preload.list([:author, { comments: :likes }])
    #   # => [#<data name=:author, children=[]>,
    #   #     #<data name=:comments, children=[#<data name=:likes, children=[]>]>]
    def self.list(associations)
      case associations
      when Hash  then associations.map { |name, nested| new(name.to_sym, list(nested)) }
      when Array then merge(associations.flat_map { |nested| list(nested) })
      else [new(associations.to_sym, [])]
      end
    end

    # Combines preloads of the same association.
    def self.merge(preloads)
      preloads.group_by(&:name).map { |name, same| new(name, merge(same.flat_map(&:children))) }
    end

    # The argument Active Record's +preload+ takes for this preload.
    def argument
      children.empty? ? name : { name => children.map(&:argument) }
    end
  end
end
