# frozen_string_literal: true

require "test_helper"

class TestRelationMethods < BusloadTest
  test "busload preloads nested associations in one statement and returns the relation loaded" do
    users = assert_queries_count(1) { User.order(:id).busload(:latest_post, posts: %i[user comments likes]) }

    assert_predicate users, :loaded?
    assert_no_queries do
      alice = users.first
      assert_equal @second, alice.latest_post
      assert_equal [@first, @second], alice.posts.sort_by(&:id)
      assert_equal [@comment], alice.posts.find { |post| post == @first }.comments
      assert_equal(1, alice.posts.sum { |post| post.likes.size })
      assert_same alice, alice.posts.first.user
    end
  end

  test "busload with no arguments loads the preloads already on the relation" do
    users = assert_queries_count(1) { User.order(:id).preload(:posts).busload }

    assert_no_queries { assert_equal [@first, @second], users.first.posts.sort_by(&:id) }
  end

  test "busload casts values the way a normal load does" do
    users = User.where(id: @alice.id).busload

    assert_equal User.find(@alice.id).attributes, users.first.attributes
  end

  test "busload loads includes that join, and eager_load, in the same statement" do
    joined = assert_queries_count(1) { User.includes(:posts).where(posts: { title: "Third" }).busload }
    eager = assert_queries_count(1) { User.order(:id).eager_load(posts: :comments).busload }

    assert_no_queries do
      assert_equal([[@bob, [@third]]], joined.map { |user| [user, user.posts.to_a] })
      assert_equal [@comment], eager.first.posts.find { |post| post == @first }.comments
    end
  end

  test "busload merges preloads of the same association" do
    users = assert_queries_count(1) { User.where(id: @alice.id).preload(posts: :comments).busload(posts: :likes) }

    assert_no_queries do
      post = users.first.posts.find { |each| each == @first }
      assert_equal [@comment], post.comments
      assert_equal 1, post.likes.size
    end
  end

  test "busload carries strict loading and readonly onto the records" do
    strict = User.where(id: @alice.id).strict_loading.busload(:posts)
    readonly = Post.readonly.busload

    assert_raises(ActiveRecord::StrictLoadingViolationError) { strict.first.posts.first.comments.to_a }
    assert readonly.all?(&:readonly?)
  end

  test "busload raises when a CTE name is too long for the database" do
    assert_raises(Busload::Error) { User.all.busload(:posts_with_an_association_name_long_enough_to_go_past_the_limit) }
  end
end
