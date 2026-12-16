# frozen_string_literal: true

require "test_helper"

class TestHasAndBelongsToMany < BusloadTest
  setup do
    @group = Group.create!(users: [@alice, @bob])
    @other = Group.create!(users: [@bob])
  end

  test "busload loads has_and_belongs_to_many, and its preloads, in one statement" do
    groups = Group.order(:id).busload(users: :posts)

    assert_queries_count(1) { groups.load }
    assert_no_queries do
      assert_equal([[@alice, @bob], [@bob]], groups.map { |group| group.users.sort_by(&:id) })
      assert_equal [@third], groups.last.users.first.posts
    end
  end

  test "Busload::Preloader loads has_and_belongs_to_many in one statement" do
    groups = Group.order(:id).to_a

    assert_queries_count(1) { Busload::Preloader.new(records: groups, associations: :users).call }
    assert_no_queries { assert_equal([[@alice, @bob], [@bob]], groups.map { |group| group.users.sort_by(&:id) }) }
  end

  test "busload doesn't log has_and_belongs_to_many as loading separately" do
    log = capture_log { Group.busload(:users).load }

    assert_not_includes log, "loads separately"
  end
end
