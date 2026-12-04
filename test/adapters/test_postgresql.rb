# frozen_string_literal: true

require "test_helper"

class TestPostgreSQL < BusloadTest
  test "loads on adapters built on Active Record's PostgreSQL adapter" do
    users, = Busload.load(PostGISUser.order(:id))

    assert_equal PostGISUser.order(:id).pluck(:id), users.map(&:id)
  end

  test "sends each record as a JSON array of its columns' text" do
    assert_queries_match(/array_to_json\(ARRAY\[/) { Busload.load(User.all) }
    assert_no_queries_match(/\bt::text/) { Busload.load(User.all) }
  end

  test "sends record text when it can't know a relation's columns" do
    assert_queries_match(/\bt::text/) { Busload.load(User.select(:id, :name)) }
    assert_queries_match(/\bt::text/) { Busload.load(User.from("(SELECT id, name FROM users) users")) }
  end
end
