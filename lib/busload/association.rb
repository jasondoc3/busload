# frozen_string_literal: true

module Busload
  # A preloaded association, loaded by a CTE that selects its keys from its
  # owner's CTE:
  #
  #   SELECT posts.* FROM posts WHERE posts.user_id IN (SELECT busload_0.id FROM busload_0)
  class Association
    # Returns nil when the association can't be planned up front.
    def self.plan(owner, name)
      reflection = owner.model.reflect_on_association(name)
      new(owner, reflection) if owner.preloadable? && plannable?(reflection)
    end

    def self.plannable?(reflection)
      return false unless reflection
      return false if reflection.polymorphic? || reflection.through_reflection?

      !reflection.scope&.arity&.positive? && !reflection.join_foreign_key.is_a?(Array)
    end

    attr_reader :cte

    def initialize(owner, reflection)
      @owner = owner
      @reflection = reflection
      @cte = CTE.new(scope.where(keys_in_owner))
    end

    def associate
      preloader = preloader_for(@owner.records)
      @cte.records.each { |record| preloader.set_inverse(record) }
      preloader.load_records(@cte.records)
      preloader.run
    end

    private

    # Active Record builds the preload scope from the owner's class alone.
    def scope
      preloader_for([@owner.model.allocate]).scope
    end

    def keys_in_owner
      owner_cte = Arel::Table.new(@owner.name)
      key = @reflection.klass.arel_table[@reflection.join_primary_key]
      key.in(owner_cte.project(owner_cte[@reflection.join_foreign_key]))
    end

    def preloader_for(owners)
      ActiveRecord::Associations::Preloader::Association.new(
        @reflection.klass, owners, @reflection, @owner.preload_scope, nil, true
      )
    end
  end
end
