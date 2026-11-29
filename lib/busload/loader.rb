# frozen_string_literal: true

module Busload
  # Loads relations and their preloads in one statement, with a CTE for each
  # relation and preload. Preloads that can't be planned up front are deferred
  # to Active Record.
  class Loader
    def initialize(relations)
      @relations = relations
      @ctes = []
      @associations = []
    end

    def load
      roots = @relations.reject(&:loaded?).map { |relation| CTE.new(relation) }
      return @relations if roots.empty?

      ensure_same_database(roots)
      roots.each { |cte| plan(cte, cte.preloads) }
      run(roots.first.model)
      @associations.each(&:associate)
      @ctes.each(&:run_deferred_preloads)
      @relations
    end

    private

    def ensure_same_database(ctes)
      return if ctes.map { |cte| cte.model.connection_pool }.uniq.one?

      raise Error, "Busload can only combine relations that use the same database"
    end

    def plan(cte, preloads)
      cte.name = "busload_#{@ctes.size}"
      @ctes << cte
      preloads.each { |preload| plan_preload(cte, preload) }
    end

    def plan_preload(owner, preload)
      association = Association.plan(owner, preload.name)

      if association
        @associations << association
        plan(association.cte, Preload.merge(association.cte.preloads + preload.children))
      else
        owner.defer(preload)
      end
    end

    def run(model)
      model.with_connection do |connection|
        results = Adapters.for(connection).select_all(@ctes.to_h { |cte| [cte.name, cte.sql] })
        @ctes.zip(results) { |cte, result| cte.load(result) }
      end
    end
  end
end
