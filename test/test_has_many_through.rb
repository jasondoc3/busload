# frozen_string_literal: true

require "test_helper"

class TestHasManyThrough < BusloadTest
  test "busload loads has_many :through, and its preloads, in one statement" do
    users = User.order(:id).busload(comments: :post)

    assert_queries_count(1) { users.load }
    assert_no_queries do
      assert_equal([[@comment], []], users.map { |user| user.comments.to_a })
      assert_equal @first, users.first.comments.first.post
      assert_predicate users.first.association(:posts), :loaded?, "unlike Active Record, the middle stays loaded"
    end
  end

  test "busload loads has_one :through with a different source in one statement" do
    comment = assert_queries_count(1) { Comment.where(id: @comment.id).busload(:author).first }

    assert_no_queries { assert_equal @alice, comment.author }
  end

  test "busload loads has_many :through that goes through another has_many :through in one statement" do
    user = assert_queries_count(1) { User.where(id: @alice.id).busload(:commented_posts).first }

    assert_no_queries { assert_equal [@first], user.commented_posts.to_a }
  end

  test "busload loads has_many :through whose first hop is polymorphic in one statement" do
    @comment.update!(subject: @alice)
    @third.comments.create!(subject: @bob)
    @third.comments.create!(subject_type: "Post", subject_id: @alice.id)

    users = User.order(:id).busload(:mentioning_posts)

    assert_queries_count(1) { users.load }
    assert_no_queries { assert_equal([[@first], [@third]], users.map { |user| user.mentioning_posts.to_a }) }
  end

  test "busload loads has_many :through under an eager loaded owner as Active Record does" do
    user = assert_queries_count(3) { User.where(id: @alice.id).eager_load(:posts).busload(:comments).first }

    assert_no_queries { assert_equal [@comment], user.comments.to_a }
  end

  test "Busload::Preloader loads has_many :through in one statement" do
    users = User.order(:id).to_a

    assert_queries_count(1) { Busload::Preloader.new(records: users, associations: :comments).call }
    assert_no_queries { assert_equal([[@comment], []], users.map { |user| user.comments.to_a }) }
  end

  test "busload loads has_many :through with a source_type in one more statement" do
    @comment.update!(subject: @alice)
    @first.comments.create!(subject: @second)

    post = assert_queries_count(2) { Post.where(id: @first.id).busload(:mentioned_users).first }

    assert_no_queries { assert_equal [@alice], post.mentioned_users.to_a }
  end

  test "Busload::Preloader loads has_many :through with nested preloads in an array" do
    @comment.update!(subject: @alice)
    users = User.where(id: @alice.id).to_a

    assert_queries_count(2) do
      Busload::Preloader.new(records: users, associations: { comments: [:post, { subject: :likes }] }).call
    end
    assert_no_queries do
      comment = users.first.comments.first
      assert_equal @first, comment.post
      assert_equal 1, comment.subject.likes.size
      assert_equal @alice, comment.subject
    end
  end

  test "Busload::Preloader loads preloads under the association a has_many :through goes through" do
    comment = Comment.find(@comment.id)

    assert_queries_count(1) { Busload::Preloader.new(records: [comment], associations: [:author, { post: :likes }]).call }
    assert_no_queries do
      assert_equal @alice, comment.author
      assert_equal 1, comment.post.likes.size
    end
  end

  test "busload loads the association a has_many :through goes through once with its other preloads" do
    comment = Comment.where(id: @comment.id).busload(:author, post: :likes)

    assert_no_queries_match(/FROM "posts".+FROM "posts"/m) { comment.load }
    assert_no_queries { assert_equal 1, comment.first.post.likes.size }
  end

  test "Busload::Preloader loads has_many :through that goes through another has_many :through in one statement" do
    users = User.where(id: @alice.id).to_a

    assert_queries_count(1) { Busload::Preloader.new(records: users, associations: :commented_posts).call }
    assert_no_queries { assert_equal [@first], users.first.commented_posts.to_a }
  end

  test "busload loads has_many :through over a scoped association with only what's in its scope" do
    @second.comments.create!(body: "Other")

    user = assert_queries_count(1) { User.where(id: @alice.id).busload(:first_post_comments).first }

    assert_no_queries { assert_equal [@comment], user.first_post_comments.to_a }
  end

  test "busload loads two has_many :through going through the same association in one statement" do
    like = Like.find_by!(likeable: @first)
    users = User.where(id: @alice.id).busload(:comments, :post_likes)

    assert_no_queries_match(/FROM "posts".+FROM "posts"/m) { assert_queries_count(1) { users.load } }
    assert_no_queries { assert_equal [[@comment], [like]], [users.first.comments.to_a, users.first.post_likes.to_a] }
  end

  test "leaves has_many :through with a scope to Active Record" do
    @first.comments.create!(body: "Meh")

    user = User.where(id: @alice.id).busload(:nice_comments).first

    assert_no_queries { assert_equal [@comment], user.nice_comments.to_a }
  end
end
