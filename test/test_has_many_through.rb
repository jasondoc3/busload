# frozen_string_literal: true

require "test_helper"

class TestHasManyThrough < BusloadTest
  test "busload loads has_many :through, and its preloads, in one statement" do
    users = User.order(:id).busload(comments: :post)

    assert_queries_count(1) { users.load }
    assert_no_queries do
      assert_equal([[@comment], []], users.map { |user| user.comments.to_a })
      assert_equal @first, users.first.comments.first.post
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

  test "Busload::Preloader loads has_many :through in one statement" do
    users = User.order(:id).to_a

    assert_queries_count(1) { Busload::Preloader.new(records: users, associations: :comments).call }
    assert_no_queries { assert_equal([[@comment], []], users.map { |user| user.comments.to_a }) }
  end

  test "leaves has_many :through with a scope to Active Record" do
    @first.comments.create!(body: "Meh")

    user = User.where(id: @alice.id).busload(:nice_comments).first

    assert_no_queries { assert_equal [@comment], user.nice_comments.to_a }
  end
end
