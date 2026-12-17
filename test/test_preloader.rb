# frozen_string_literal: true

require "test_helper"

class TestPreloader < BusloadTest
  test "preloads nested associations onto the records given, in one statement" do
    users = User.order(:id).to_a

    assert_queries_count(1) do
      Busload::Preloader.new(records: users, associations: [:latest_post, { posts: %i[comments likes] }]).call
    end

    assert_no_queries do
      alice = users.first
      assert_equal @second, alice.latest_post
      assert_equal [@first, @second], alice.posts.sort_by(&:id)
      assert_equal [@comment], alice.posts.find { |post| post == @first }.comments
      assert_equal(1, alice.posts.sum { |post| post.likes.size })
      assert_same alice, alice.posts.first.user
    end
  end

  test "sets the parent before the records' callbacks run" do
    posts = Post.where(id: @first.id).to_a

    assert_queries_count(1) { Busload::Preloader.new(records: posts, associations: :notes).call }
  end

  test "logs what Active Record loads instead" do
    log = capture_log { Busload::Preloader.new(records: [@alice], associations: :nice_comments).call }

    assert_includes log, "User#nice_comments loads separately because it goes through another association"
  end

  test "leaves preloads with nested preloads in an array to Active Record" do
    @comment.update!(subject: @first)
    users = User.where(id: @alice.id).to_a

    Busload::Preloader.new(records: users, associations: { comments: [:post, { subject: :likes }] }).call

    assert_no_queries { assert_equal 1, users.first.comments.first.subject.likes.size }
  end

  test "preloads records of different models together" do
    alice = User.find(@alice.id)
    first = Post.find(@first.id)

    assert_queries_count(1) { Busload::Preloader.new(records: [alice, first], associations: :likes).call }
    assert_no_queries { assert_equal [1, 1], [alice.likes.size, first.likes.size] }
  end

  test "leaves what it can't do in one statement to Active Record" do
    likes = Like.order(:id).to_a
    users = [User.find(@alice.id)]

    Busload::Preloader.new(records: likes, associations: :likeable).call
    Busload::Preloader.new(records: users, associations: :comments, scope: Comment.where(body: "Nice")).call

    assert_no_queries do
      assert_equal [@first, @alice], likes.map(&:likeable)
      assert_equal [@comment], users.first.comments
    end
  end

  test "matches by the records' values in memory, like Active Record" do
    post = Post.find(@first.id)
    post.user_id = @bob.id

    Busload::Preloader.new(records: [post], associations: :user).call

    assert_no_queries { assert_equal @bob, post.user }
  end

  test "keeps associations already loaded, like Active Record" do
    alice = User.find(@alice.id)
    alice.posts.load.first.title = "Edited"

    assert_queries_count(1) { Busload::Preloader.new(records: [alice], associations: %i[posts latest_post]).call }
    assert_no_queries do
      assert_equal "Edited", alice.posts.first.title
      assert_equal @second, alice.latest_post
    end
  end

  test "preloads under associations already loaded" do
    alice = User.find(@alice.id)
    alice.posts.load

    assert_queries_count(1) { Busload::Preloader.new(records: [alice], associations: { posts: :comments }).call }
    assert_no_queries { assert_equal [@comment], alice.posts.find { |post| post == @first }.comments }
  end

  test "reuses records it loads for what Active Record loads instead" do
    @comment.update!(subject: @first)
    comment = Comment.find(@comment.id)

    assert_queries_count(1) { Busload::Preloader.new(records: [comment], associations: %i[post subject]).call }
    assert_same comment.post, comment.subject
  end

  test "does nothing for no records" do
    assert_no_queries { Busload::Preloader.new(records: [], associations: :posts).call }
  end
end
