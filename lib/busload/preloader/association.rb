# frozen_string_literal: true

module Busload
  class Preloader
    # One association of a model to preload, built on Active Record's preloader
    # for one association.
    class Association # :nodoc:
      attr_reader :reflection

      # Adds the through preloads of each has_many :through among +preloads+,
      # merged with the others so each association loads once.
      def self.with_through_preloads(model, scope, preloads)
        through = preloads.flat_map { |preload| new(model, preload.name, scope).through_preloads(preload) }
        Load::Preload.merge(preloads + through)
      end

      def initialize(model, name, scope = nil, klass = nil)
        @model = model
        @name = name
        @reflection = model._reflect_on_association(name)
        @scope = scope
        @klass = klass
      end

      # Why Busload can't load the association in SQL, or nil when it can.
      def reason
        if reflection.nil? then "there's no such association"
        elsif reflection.polymorphic? then "it's polymorphic"
        elsif reflection.through_reflection? then "it goes through another association"
        elsif reflection.scope&.arity.to_i.positive? then "its scope depends on the owner"
        else key_reason
        end
      end

      # Logs, at debug level, that Active Record loads the association instead.
      def log_loads_separately(reason)
        return if busloaded_polymorphic? || through_and_source

        @model.logger&.debug { "  #{log_name} #{@model.name}##{@name} loads separately because #{reason}" }
      end

      # The association's records whose key is in +keys+: a list of values, or
      # an Arel subquery.
      def relation_for(keys)
        key = klass.arel_table[reflection.join_primary_key(klass)]
        preloader([@model.allocate]).scope.where(key.in(keys))
      end

      # Active Record doesn't apply a through association's scope to the
      # through and source associations when they're already loaded.
      def through_and_source
        return unless reflection&.through_reflection? && reflection.scope.nil?

        [reflection.through_reflection.name, reflection.source_reflection.name]
      end

      # The preloads that load a through association's through and source
      # associations, for Active Record to fill it from.
      def through_preloads(preload)
        through, source = through_and_source
        return [] unless through

        through_preload = Load::Preload.new(through, [Load::Preload.new(source, preload.children)])
        [through_preload, *Association.new(@model, through, @scope).through_preloads(through_preload)]
      end

      def polymorphic_keys(owners)
        return {} unless busloaded_polymorphic?

        owners.group_by { |owner| owner.association(@name).klass }.except(nil)
              .transform_values { |same| same.filter_map { |owner| owner[reflection.foreign_key] }.uniq }
      end

      # Active Record's preloader for this association on +owners+. Busload
      # links each loaded record to its owner with +set_inverse+ while
      # instantiating it, then attaches the records with +load_records+ and
      # +run+.
      def preloader(owners)
        ActiveRecord::Associations::Preloader::Association.new(klass, owners, reflection, @scope, nil, true)
      end

      private

      def busloaded_polymorphic?
        reflection&.polymorphic? && reflection.scope.nil?
      end

      def klass
        @klass || reflection.klass
      end

      def key_reason
        if reflection.join_foreign_key.is_a?(Array)
          "it has a composite key"
        elsif @model.columns_hash[reflection.join_foreign_key]&.sql_type !=
              reflection.klass.columns_hash[reflection.join_primary_key]&.sql_type
          "its key types don't match"
        end
      end

      # Styled like the names on Active Record's SQL log lines.
      def log_name
        ActiveSupport::LogSubscriber.colorize_logging ? "\e[1m\e[36mBusload\e[0m" : "Busload"
      end
    end
  end
end
