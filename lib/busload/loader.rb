# frozen_string_literal: true

module Busload
  # Loads relations and their preloads by running their Plan: one statement
  # for its CTEs, then Active Record for the preloads it deferred.
  class Loader
    def initialize(relations)
      @relations = relations
    end

    def load
      relations = @relations.reject(&:loaded?)
      return @relations if relations.empty?

      ensure_same_database(relations)
      plan = Plan.new(relations)
      run(plan.ctes)
      run_deferred(plan.deferred)
      @relations
    end

    private

    def ensure_same_database(relations)
      return if relations.map { |relation| relation.model.connection_pool }.uniq.one?

      raise Error, "Busload can only combine relations that use the same database"
    end

    def run(ctes)
      ctes.first.model.with_connection do |connection|
        ensure_names_fit(ctes, connection)
        results = Adapters.for(connection).select_all(ctes.to_h { |cte| [cte.name, cte.sql] })
        ctes.zip(results) { |cte, result| cte.load(result) }
      end
    end

    # Databases cut off long names, which could make two CTEs share one.
    def ensure_names_fit(ctes, connection)
      too_long = ctes.find { |cte| cte.name.bytesize > connection.max_identifier_length }
      raise Error, "Busload's CTE name #{too_long.name} is too long; preload fewer levels deep" if too_long
    end

    def run_deferred(deferred)
      deferred.each do |cte, preloads|
        ActiveRecord::Associations::Preloader.new(
          records: cte.records, associations: preloads.map(&:argument), scope: cte.preload_scope
        ).call
      end
    end
  end
end
