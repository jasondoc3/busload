# frozen_string_literal: true

module Busload
  # What a busload loads: a CTE for each relation and each preload that can
  # be loaded in the statement, in order, and the preloads left for Active
  # Record to run afterwards, by the CTE whose records they're for.
  class Plan
    attr_reader :ctes, :deferred

    def initialize(relations)
      @ctes = []
      @deferred = Hash.new { |deferred, cte| deferred[cte] = [] }

      relations.each_with_index do |relation, index|
        cte = CTE.new(relation, "busload_#{index}")
        add(cte, cte.preloads)
      end
    end

    private

    def add(cte, preloads)
      @ctes << cte
      preloads.each { |preload| add_preload(cte, preload) }
    end

    def add_preload(owner, preload)
      reflection = owner.model.reflect_on_association(preload.name)
      return @deferred[owner] << preload unless whole_rows?(owner) && plannable?(reflection)

      cte = owner.cte_for(reflection)
      add(cte, Preload.merge(cte.preloads + preload.children))
    end

    # An association's CTE selects its keys from the owner's CTE by column
    # name, so the owner must select whole rows.
    def whole_rows?(cte)
      !cte.relation.eager_loading? && cte.relation.select_values.empty?
    end

    # The association's keys must be single columns known before any owner is
    # loaded.
    def plannable?(reflection)
      return false unless reflection
      return false if reflection.polymorphic? || reflection.through_reflection?

      !reflection.scope&.arity&.positive? && !reflection.join_foreign_key.is_a?(Array)
    end
  end
end
