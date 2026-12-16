# frozen_string_literal: true

require "test_helper"

class TestRelationMethods < BusloadTest
  test "busload preloads nested associations, loading them in one statement" do
    users = User.order(:id).busload(:latest_post, posts: %i[user comments likes])

    assert_not_predicate users, :loaded?
    assert_queries_count(1) { users.load }
    assert_no_queries do
      alice = users.first
      assert_equal @second, alice.latest_post
      assert_equal [@first, @second], alice.posts.sort_by(&:id)
      assert_equal [@comment], alice.posts.find { |post| post == @first }.comments
      assert_equal(1, alice.posts.sum { |post| post.likes.size })
      assert_same alice, alice.posts.first.user
    end
  end

  test "busload sets the parent before the records' callbacks run" do
    assert_queries_count(1) { User.where(id: @alice.id).busload(posts: :notes).load }
  end

  test "busload logs what Active Record loads instead" do
    log = capture_log { User.busload(:nice_comments).load }

    assert_includes log, "User#nice_comments loads separately because it goes through another association"
  end

  test "busload leaves associations whose key types differ to Active Record" do
    link = Link.create!(post_id: @first.id.to_s)

    assert_equal [link], Post.where(id: @first.id).busload(:links).first.links
  end

  test "busload chains like any relation" do
    users = User.busload(posts: :comments).where(name: "Alice").order(:id)

    alice = assert_queries_count(1) { users.to_a.sole }
    assert_no_queries { assert_equal [@comment], alice.posts.find { |post| post == @first }.comments }
  end

  test "busload carries through queries that build on the relation" do
    alice = assert_queries_count(1) { User.busload(:posts).find_by(name: "Alice") }

    assert_no_queries { assert_equal [@first, @second], alice.posts.sort_by(&:id) }
  end

  test "busload needs arguments, like preload" do
    assert_raises(ArgumentError) { User.all.busload }
  end

  test "busload casts values the way a normal load does" do
    @alice.update!(balance: "12345678901234567890.0123456789", settings: "dark")
    @first.update!(
      metadata: { "rating" => 4.5, "history" => [1.5] }, tags: ["a,b", '"c"', nil], blob: "\x00\xff\\".b
    )
    eager = -> { User.eager_load(:posts).order(:id, "posts.id") }
    selected = -> { User.select(:id, :settings).eager_load(:posts).order(:id, "posts.id") }

    assert_equal attributes_of(User.order(:id).preload(:posts)), attributes_of(User.order(:id).busload(:posts))
    assert_equal attributes_of(eager.call), attributes_of(Busload.load(eager.call).first)
    assert_equal attributes_of(selected.call), attributes_of(Busload.load(selected.call).first)
  end

  test "busload reuses records it loads for what Active Record loads instead" do
    @comment.update!(subject: @first)

    post = assert_queries_count(1) { Post.where(id: @first.id).busload(comments: :subject).first }
    assert_no_queries { assert_same post, post.comments.first.subject }
  end

  test "busload doesn't reuse records it loads with a custom select" do
    @comment.update!(subject: @first)

    post = Post.select(:id, :user_id).where(id: @first.id).busload(comments: :subject).first

    assert_equal "First", post.comments.first.subject.title
  end

  test "busload loads a relation selecting from a subquery" do
    users = -> { User.from("(SELECT id, name FROM users) users").order(:id) }

    assert_equal users.call.map(&:attributes), Busload.load(users.call).first.map(&:attributes)
  end

  test "busload loads with the relation's preloads, includes and eager_load in the same statement" do
    preloaded = User.order(:id).preload(:latest_post).busload(:posts)
    joined = User.includes(:posts).where(posts: { title: "Third" }).busload(:posts)
    eager = User.order(:id).eager_load(posts: :comments).busload(:posts)

    assert_queries_count(1) { preloaded.load }
    assert_queries_count(1) { joined.load }
    assert_queries_count(1) { eager.load }
    assert_no_queries do
      assert_equal @second, preloaded.first.latest_post
      assert_equal([[@bob, [@third]]], joined.map { |user| [user, user.posts.to_a] })
      assert_equal [@comment], eager.first.posts.find { |post| post == @first }.comments
    end
  end

  test "busload merges preloads of the same association" do
    users = User.where(id: @alice.id).preload(posts: :comments).busload(posts: :likes)

    assert_queries_count(1) { users.load }
    assert_no_queries do
      post = users.first.posts.find { |each| each == @first }
      assert_equal [@comment], post.comments
      assert_equal 1, post.likes.size
    end
  end

  test "busload carries strict loading and readonly onto the records" do
    strict = User.where(id: @alice.id).strict_loading.busload(:posts)
    readonly = Post.readonly.busload(:user)

    assert_raises(ActiveRecord::StrictLoadingViolationError) { strict.first.posts.first.comments.to_a }
    assert readonly.all?(&:readonly?)
  end

  test "busload loads associations with long names" do
    users = User.where(id: @alice.id).busload(:posts_with_an_association_name_long_enough_to_go_past_the_limit)

    alice = assert_queries_count(1) { users.to_a.sole }
    assert_equal [@first, @second], alice.posts_with_an_association_name_long_enough_to_go_past_the_limit.sort_by(&:id)
  end

  private

  def attributes_of(users)
    users.map { |user| [user.attributes, user.posts.sort_by(&:id).map(&:attributes)] }.inspect
  end
end
