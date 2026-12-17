# frozen_string_literal: true

module Busload
  # A drop-in for ActiveRecord::Associations::Preloader that preloads in one
  # query:
  #
  #   Busload::Preloader.new(records: users, associations: { posts: :comments }).call
  #
  # What it can't load in one query is left to Active Record's preloader.
  class Preloader
    attr_reader :records, :associations, :scope, :associate_by_default

    def initialize(records:, associations:, scope: nil, available_records: [], associate_by_default: true)
      @records = records
      @associations = associations
      @scope = scope
      @available_records = available_records || []
      @associate_by_default = associate_by_default
    end

    def empty?
      associations.nil? || records.empty?
    end

    def call
      return active_record_preloader(records, associations, @available_records).call unless busloadable?
      return [] if empty?

      @roots = []
      @polymorphic_targets = Load::PolymorphicTargets.new
      @deferred = []
      plan(records, Load::Preload.parse(associations))
      available_records = busload
      @deferred.each { |owners, preloads| active_record_preloader(owners, preloads, available_records).call }
      []
    end

    private

    def busloadable?
      scope.nil? && @available_records.empty? && associate_by_default
    end

    def plan(records, preloads)
      records.group_by(&:class).each do |model, owners|
        Association.with_through_preloads(model, nil, preloads).each { |preload| plan_preload(model, owners, preload) }
      end
    end

    def plan_preload(model, owners, preload)
      preload => { name:, children: }
      association = Association.new(model, name)
      return defer(model, association, owners, preload) if association.reason

      loaded, unloaded = owners.partition { |owner| owner.association(name).loaded? }
      plan(loaded.flat_map { |owner| Array(owner.association(name).target) }, children)
      @roots << root_for(association, unloaded, children) if unloaded.any?
    end

    # Active Record loads it after the busload, so it can reuse what that
    # loaded.
    def defer(model, association, owners, preload)
      association.log_loads_separately(association.reason)
      unloaded = owners.reject { |owner| owner.association(preload.name).loaded? }
      @polymorphic_targets.add(model, preload.name, nil, unloaded, preload.children.map(&:argument))
      @deferred << [owners, preload.argument]
    end

    # Loads the roots in one query, and returns what it loaded with every
    # column. Keeps the first copy of each record, so a polymorphic belongs_to
    # shares what another root loads.
    def busload
      roots = @roots + @polymorphic_targets.roots
      return [] if roots.empty?

      load = Load.new(roots)
      load.run
      load.complete_records.uniq { |record| [record.class.base_class, record.id] }
    end

    def root_for(association, owners, children)
      keys = owners.filter_map { |owner| owner[association.reflection.join_foreign_key] }.uniq
      relation = association.relation_for(keys)
      relation = relation.preload(children.map(&:argument)) if children.any?
      Load::Root.new(relation:, preloader: association.preloader(owners))
    end

    def active_record_preloader(records, associations, available_records)
      ActiveRecord::Associations::Preloader.new(
        records:, associations:, scope:, available_records:, associate_by_default:
      )
    end
  end
end
