# frozen_string_literal: true

require "test_helper"

class TestBusload < BusloadTest
  test "loads what Active Record loads instead once for every relation" do
    @comment.update!(subject: @first)
    other = @third.comments.create!(subject: @second)

    comments = assert_queries_count(2) do
      Busload.load(Comment.where(id: @comment.id).preload(:subject), Comment.where(id: other.id).preload(:subject))
    end
    assert_no_queries { assert_equal([@first, @second], comments.map { |relation| relation.first.subject }) }
  end

  test "loads relations in one statement and returns them loaded, in order" do
    users, posts = assert_queries_count(1) { Busload.load(User.order(:id), Post.where(title: "Third")) }

    assert_predicate users, :loaded?
    assert_predicate posts, :loaded?
    assert_equal [@alice, @bob], users.to_a
    assert_equal [@third], posts.to_a
  end

  test "loads every relation's preloads in the same statement" do
    users, posts = assert_queries_count(1) do
      Busload.load(User.order(:id).includes(:posts), Post.where(title: "First").preload(:comments))
    end

    assert_no_queries do
      assert_equal([2, 1], users.map { |user| user.posts.size })
      assert_equal [@comment], posts.first.comments
    end
  end

  test "leaves preloads it can't put in the statement to Active Record" do
    likes, users = Busload.load(Like.order(:id).preload(:likeable), User.where(id: @alice.id).preload(:comments))

    assert_no_queries do
      assert_equal [@first, @alice], likes.map(&:likeable)
      assert_equal [@comment], users.first.comments
    end
  end

  test "loads association collections and sets their inverses" do
    assert_queries_count(1) { Busload.load(@alice.posts, @bob.posts) }

    assert_no_queries do
      assert_predicate @alice.posts, :loaded?
      assert_equal [@third], @bob.posts.to_a
      assert_same @alice, @alice.posts.first.user
    end
  end

  test "skips relations that are already loaded or empty" do
    loaded = User.all.load

    assert_queries_count(1) do
      _, none = Busload.load(loaded, User.none)
      assert_empty none
    end
  end

  test "loads on adapters built on Active Record's PostgreSQL adapter" do
    users, = Busload.load(PostGISUser.order(:id))

    assert_equal PostGISUser.order(:id).pluck(:id), users.map(&:id)
  end

  test "raises for relations on different databases" do
    assert_raises(Busload::Error) { Busload.load(User.all, OtherDatabaseUser.all) }
  end
end
