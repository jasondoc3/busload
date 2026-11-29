# frozen_string_literal: true

module Busload
  # Loads relations and their preloads in one statement, with a CTE for each
  # relation and preload. Preloads that can't be planned up front are deferred
  # to Active Record.
  class Loader
    def initialize(relations)
      @relations = relations
      @ctes = []
    end

    def load
      relations = @relations.reject(&:loaded?)
      return @relations if relations.empty?

      ensure_same_database(relations)
      relations.each_with_index do |relation, index|
        cte = CTE.new(relation, "busload_#{index}")
        plan(cte, cte.preloads)
      end
      run
      @ctes.each(&:run_deferred_preloads)
      @relations
    end

    private

    def ensure_same_database(relations)
      return if relations.map { |relation| relation.model.connection_pool }.uniq.one?

      raise Error, "Busload can only combine relations that use the same database"
    end

    def plan(cte, preloads)
      @ctes << cte
      preloads.each { |preload| plan_preload(cte, preload) }
    end

    def plan_preload(owner, preload)
      cte = owner.cte_for(preload.name)
      return owner.defer(preload) unless cte

      plan(cte, Preload.merge(cte.preloads + preload.children))
    end

    def run
      @ctes.first.model.with_connection do |connection|
        ensure_names_fit(connection)
        results = Adapters.for(connection).select_all(@ctes.to_h { |cte| [cte.name, cte.sql] })
        @ctes.zip(results) { |cte, result| cte.load(result) }
      end
    end

    # Databases cut off long names, which could make two CTEs share one.
    def ensure_names_fit(connection)
      too_long = @ctes.find { |cte| cte.name.bytesize > connection.max_identifier_length }
      raise Error, "Busload's CTE name #{too_long.name} is too long; preload fewer levels deep" if too_long
    end
  end
end
