# frozen_string_literal: true

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)
require "busload"

require "minitest/autorun"
require "minitest/pride"
require "active_support/test_case"
require "active_record/testing/query_assertions"
require "database_cleaner/active_record"
require "activerecord-postgis-adapter"

# Defaults to the database in compose.yaml.
ActiveRecord::Base.establish_connection(ENV.fetch("DATABASE_URL", "postgres://postgres@127.0.0.1:55432/busload_test"))

require_relative "support/schema"
require_relative "support/models"

ActiveSupport.test_order = :random

DatabaseCleaner.strategy = :transaction

class BusloadTest < ActiveSupport::TestCase
  include ActiveRecord::Assertions::QueryAssertions

  setup do
    DatabaseCleaner.start

    @alice = User.create!(name: "Alice", settings: { "theme" => "dark" }, scores: [1, 2], balance: "1.5")
    @bob = User.create!(name: "Bob")
    @first = @alice.posts.create!(title: "First")
    @second = @alice.posts.create!(title: "Second")
    @third = @bob.posts.create!(title: "Third")
    @comment = @first.comments.create!(body: "Nice")
    Like.create!(likeable: @first)
    Like.create!(likeable: @alice)
  end

  teardown { DatabaseCleaner.clean }

  private

  # What Active Record's logger writes in the block, at debug level.
  def capture_log
    io = StringIO.new
    old_logger = ActiveRecord::Base.logger
    ActiveRecord::Base.logger = Logger.new(io, level: :debug)
    yield
    io.string
  ensure
    ActiveRecord::Base.logger = old_logger
  end
end
