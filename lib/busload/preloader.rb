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
      return active_record_preloader(records, associations).call unless busloadable?
      return [] if empty?

      roots = plan
      Load.new(roots).run if roots.any?
      []
    end

    private

    def busloadable?
      scope.nil? && @available_records.empty? && associate_by_default
    end

    # The associations to load, each with the preloader that attaches them to
    # their owners.
    def plan
      records.group_by(&:class).flat_map do |model, owners|
        preloads.filter_map { |name, nested| plan_preload(model, owners, name, nested) }
      end
    end

    def plan_preload(model, owners, name, nested)
      association = Association.new(model, name)
      if (reason = association.reason)
        association.log_loads_separately(reason)
        active_record_preloader(owners, name => nested).call
        return
      end

      owners = owners.reject { |owner| owner.association(name).loaded? }
      return if owners.empty?

      Load::Root.new(relation: relation_for(association, owners, nested), preloader: association.preloader(owners))
    end

    def relation_for(association, owners, nested)
      keys = owners.filter_map { |owner| owner[association.reflection.join_foreign_key] }.uniq
      relation = association.relation_for(keys)
      nested.empty? ? relation : relation.preload(nested)
    end

    def preloads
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

    def active_record_preloader(records, associations)
      ActiveRecord::Associations::Preloader.new(
        records:, associations:, scope:, available_records: @available_records, associate_by_default:
      )
    end
  end
end
