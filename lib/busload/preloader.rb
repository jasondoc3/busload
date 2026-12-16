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
      @polymorphic_keys = {}
      @deferred = []
      plan(records, associations)
      available_records = busload
      @deferred.each { |owners, preloads| active_record_preloader(owners, preloads, available_records).call }
      []
    end

    private

    def busloadable?
      scope.nil? && @available_records.empty? && associate_by_default
    end

    def plan(records, associations)
      records.group_by(&:class).each do |model, owners|
        preloads(associations).each { |name, nested| plan_preload(model, owners, name, nested) }
      end
    end

    def plan_preload(model, owners, name, nested)
      association = Association.new(model, name)
      return defer(model, association, owners, name, nested) if association.reason

      loaded, unloaded = owners.partition { |owner| owner.association(name).loaded? }
      plan(loaded.flat_map { |owner| Array(owner.association(name).target) }, nested)
      @roots << root_for(association, unloaded, nested) if unloaded.any?
    end

    # Active Record loads it after the busload, so it can reuse what that
    # loaded.
    def defer(model, association, owners, name, nested)
      association.log_loads_separately(association.reason)
      add_polymorphic_keys(model, owners, name, nested)
      @deferred << [owners, { name => nested }]
    end

    # By target model across owner models, so each target loads once.
    def add_polymorphic_keys(model, owners, name, nested)
      unloaded = owners.reject { |owner| owner.association(name).loaded? }
      Association.new(model, name).polymorphic_keys(unloaded).each do |klass, ids|
        klass = klass.base_class
        target = @polymorphic_keys[[klass, nested]] ||= [Association.new(model, name, nil, klass), []]
        target.last.concat(ids)
      end
    end

    def polymorphic_roots
      @polymorphic_keys.map do |(_, nested), (association, ids)|
        relation = association.relation_for(ids.uniq)
        relation = relation.preload(nested) if nested.any?
        Load::Root.new(relation:)
      end
    end

    # Loads the roots in one query, and returns what it loaded with every
    # column. Keeps the first copy of each record, so a polymorphic belongs_to
    # shares what another root loads.
    def busload
      roots = @roots + polymorphic_roots
      return [] if roots.empty?

      load = Load.new(roots)
      load.run
      load.complete_records.uniq { |record| [record.class.base_class, record.id] }
    end

    def root_for(association, owners, nested)
      keys = owners.filter_map { |owner| owner[association.reflection.join_foreign_key] }.uniq
      relation = association.relation_for(keys)
      relation = relation.preload(nested) if nested.any?
      Load::Root.new(relation:, preloader: association.preloader(owners))
    end

    def preloads(associations)
      flatten(associations).group_by(&:first).map do |name, same|
        [name, same.filter_map(&:last)]
      end
    end

    def flatten(associations)
      case associations
      when Hash then associations.map { |name, nested| [name.to_sym, nested] }
      when Array then associations.flat_map { |nested| flatten(nested) }
      else [[associations.to_sym, nil]]
      end
    end

    def active_record_preloader(records, associations, available_records)
      ActiveRecord::Associations::Preloader.new(
        records:, associations:, scope:, available_records:, associate_by_default:
      )
    end
  end
end
