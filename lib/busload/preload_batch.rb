# frozen_string_literal: true

module Busload
  # A Preloader::Batch that loads every association query for a depth level
  # through Busload, so the level costs one statement instead of one per
  # association.
  class PreloadBatch < ActiveRecord::Associations::Preloader::Batch
    Preloader = ActiveRecord::Associations::Preloader

    # Called twice per group: first to build the relation it would have
    # loaded (returning nothing), then, once Busload has loaded that relation,
    # to return its records.
    class DeferredQuery < Preloader::Association::LoaderQuery
      attr_reader :relation

      def load_records_for_keys(keys, &block)
        return [] if keys.empty?
        return @relation.to_a.each(&block) if @relation

        @relation = relation_for(keys)
        []
      end

      private
        # Same as LoaderQuery#load_records_for_keys, minus the load.
        def relation_for(keys)
          if association_key_name.is_a?(Array)
            constraints = Hash.new { |hash, key| hash[key] = Set.new }
            keys.each do |values|
              association_key_name.zip(values).each { |name, value| constraints[name] << value }
            end
            scope.where(constraints)
          else
            scope.where(association_key_name => keys)
          end
        end
    end

    private
      def group_and_load_similar(loaders)
        groups = loaders.grep_v(Preloader::ThroughAssociation).group_by { |loader| [loader.loader_query, loader.klass] }

        batches = groups.map do |(query, _klass), similar_loaders|
          deferred = DeferredQuery.new(query.scope, query.association_key_name)
          records = Preloader::Association::LoaderRecords.new(similar_loaders, deferred)
          records.records
          [similar_loaders, deferred, records]
        end

        Busload.load(*batches.filter_map { |_, deferred, _| deferred.relation })

        batches.each do |similar_loaders, _, records|
          raw_records = records.records
          similar_loaders.each do |loader|
            loader.load_records(raw_records)
            loader.run
          end
        end
      end
  end
end
