# frozen_string_literal: true

require "json"
require "active_record"
require_relative "busload/version"
require_relative "busload/errors"
require_relative "busload/adapters"
require_relative "busload/adapters/base"
require_relative "busload/adapters/postgresql"
require_relative "busload/adapters/postgresql/decoder"
require_relative "busload/load"
require_relative "busload/load/preload"
require_relative "busload/load/cte"
require_relative "busload/load/polymorphic_targets"
require_relative "busload/preloader"
require_relative "busload/preloader/association"
require_relative "busload/buffer"
require_relative "busload/relation_methods"
require_relative "busload/model_methods"

# Busload puts Active Record work that would take many queries into one round
# trip to the database.
module Busload
  # Loads every relation, and its preloads, in a single SQL statement and
  # returns them, loaded, in the order given.
  #
  #   users, posts = Busload.load(User.active.preload(:posts), Post.recent)
  def self.load(*relations)
    unloaded = relations.reject(&:loaded?)
    Load.new(unloaded.map { |relation| Load::Root.new(relation:) }).run if unloaded.any?
    relations
  end

  # Holds Busload's writes made in the block, from anywhere in the code it
  # calls, and sends them together, in order, when the block ends. Until then
  # nothing is written, so reads in the block don't see the writes; work that
  # needs them goes in Busload.after_flush. If the block raises, nothing is
  # written.
  #
  #   Busload.buffer_writes do
  #     Busload.insert_all(Post, rows)
  #     Busload.update_all(User.where(active: false), archived: true)
  #   end
  def self.buffer_writes(&)
    Buffer.open(&)
  end

  # Whether writes are being held by Busload.buffer_writes.
  def self.buffering_writes?
    !Buffer.current.nil?
  end

  # Runs the block after the buffered writes are sent, or right away outside
  # Busload.buffer_writes.
  def self.after_flush(&)
    Buffer.current ? Buffer.current.after_flush(&) : yield
  end

  # Active Record's +insert_all+, buffered inside Busload.buffer_writes.
  def self.insert_all(target, rows, **)
    return target.insert_all(rows, **) unless Buffer.current

    Buffer.current.insert_all(target, rows, on_duplicate: :skip, **)
  end

  # Active Record's +insert_all!+, buffered inside Busload.buffer_writes. A
  # duplicate raises when the buffered writes are sent.
  def self.insert_all!(target, rows, **)
    return target.insert_all!(rows, **) unless Buffer.current

    Buffer.current.insert_all(target, rows, on_duplicate: :raise, **)
  end

  # Active Record's +upsert_all+, buffered inside Busload.buffer_writes.
  def self.upsert_all(target, rows, **)
    return target.upsert_all(rows, **) unless Buffer.current

    Buffer.current.insert_all(target, rows, on_duplicate: :update, **)
  end

  # Active Record's +update_all+, buffered inside Busload.buffer_writes.
  def self.update_all(relation, updates)
    return relation.update_all(updates) unless Buffer.current

    Buffer.current.update_all(relation, updates)
  end

  # Active Record's +delete_all+, buffered inside Busload.buffer_writes.
  def self.delete_all(relation)
    return relation.delete_all unless Buffer.current

    Buffer.current.delete_all(relation)
  end
end

ActiveSupport.on_load(:active_record) do
  ActiveRecord::Relation.include(Busload::RelationMethods)
  extend Busload::ModelMethods
end
