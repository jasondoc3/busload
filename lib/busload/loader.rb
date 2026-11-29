# frozen_string_literal: true

module Busload
  # Loads relations and their preloads in one statement, with a CTE for each
  # relation and preload. Preloads that can't be loaded in the statement are
  # left for Active Record to run afterwards.
  class Loader
    def initialize(relations)
      @relations = relations
      @ctes = []
      @deferred = Hash.new { |deferred, cte| deferred[cte] = [] }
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
      run_deferred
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
      reflection = owner.model.reflect_on_association(preload.name)
      return @deferred[owner] << preload unless whole_rows?(owner) && plannable?(reflection)

      cte = owner.cte_for(reflection)
      plan(cte, Preload.merge(cte.preloads + preload.children))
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

    def run_deferred
      @deferred.each do |cte, preloads|
        ActiveRecord::Associations::Preloader.new(
          records: cte.records, associations: preloads.map(&:argument), scope: cte.preload_scope
        ).call
      end
    end
  end
end
