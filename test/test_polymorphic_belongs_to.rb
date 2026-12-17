# frozen_string_literal: true

require "test_helper"

class TestPolymorphicBelongsTo < BusloadTest
  test "busload loads polymorphic belongs_to of every type, and their preloads, in one more statement" do
    @comment.update!(subject: @first)
    other = @third.comments.create!(subject: @bob)
    none = @third.comments.create!

    comments = Comment.where(id: [@comment.id, other.id, none.id]).order(:id).busload(subject: :likes)

    assert_queries_count(2) { comments.load }
    assert_no_queries do
      assert_equal [@first, @bob, nil], comments.map(&:subject)
      assert_equal([1, 0], comments.first(2).map { |comment| comment.subject.likes.size })
    end
  end

  test "busload loads polymorphic belongs_to side by side in the same statement" do
    @comment.update!(subject: @bob)
    other = @first.comments.create!(subject: @second)

    comment = assert_queries_count(2) do
      Comment.where(id: @comment.id).busload(:subject, post: { comments: :subject }).first
    end
    assert_no_queries do
      assert_equal @bob, comment.subject
      assert_equal @second, comment.post.comments.find { |each| each == other }.subject
    end
  end

  test "busload loads a polymorphic belongs_to target once across owners" do
    @comment.update!(subject: @bob)
    @first.comments.create!(subject: @bob)

    assert_no_queries_match(/FROM "users".+FROM "users"/m) do
      Comment.where(id: @comment.id).busload(:subject, post: { comments: :subject }).load
    end
  end

  test "busload skips preloads a polymorphic belongs_to target doesn't have, like Active Record" do
    @comment.update!(subject: @first)
    other = @third.comments.create!(subject: @bob)

    comments = Comment.where(id: [@comment.id, other.id]).order(:id).busload(subject: :user).to_a

    assert_no_queries do
      assert_equal [@first, @bob], comments.map(&:subject)
      assert_equal @alice, comments.first.subject.user
    end
  end

  test "Busload::Preloader skips preloads a polymorphic belongs_to target doesn't have, like Active Record" do
    @comment.update!(subject: @first)
    other = @third.comments.create!(subject: @bob)
    comments = Comment.where(id: [@comment.id, other.id]).order(:id).to_a

    Busload::Preloader.new(records: comments, associations: { subject: [:likes, { user: :posts }] }).call

    assert_no_queries do
      assert_equal [@first, @bob], comments.map(&:subject)
      assert_equal([1, 0], comments.map { |comment| comment.subject.likes.size })
      assert_equal [@first, @second], comments.first.subject.user.posts.sort_by(&:id)
    end
  end

  test "loads polymorphic belongs_to whose type names an STI base class as the subclass" do
    @comment.update!(subject: FeaturedPost.create!(user: @alice))
    comments = Comment.where(id: @comment.id).to_a

    Busload::Preloader.new(records: comments, associations: :subject).call

    assert_no_queries { assert_instance_of FeaturedPost, comments.first.subject }
    assert_instance_of FeaturedPost, Comment.where(id: @comment.id).busload(:subject).first.subject
  end

  test "Busload::Preloader leaves polymorphic belongs_to to a missing record nil" do
    @comment.update_columns(subject_type: "Post", subject_id: 0)
    comments = Comment.where(id: @comment.id).to_a

    Busload::Preloader.new(records: comments, associations: :subject).call

    assert_no_queries { assert_nil comments.first.subject }
  end

  test "leaves only polymorphic belongs_to with a scope to Active Record, and logs only those" do
    @comment.update!(subject: @first)
    comments = Comment.where(id: @comment.id).to_a

    log = capture_log { Busload::Preloader.new(records: comments, associations: %i[subject ordered_subject]).call }

    assert_includes log, "Comment#ordered_subject loads separately because it's polymorphic"
    assert_not_includes log, "Comment#subject loads separately"
    assert_no_queries { assert_equal [@first, @first], [comments.first.subject, comments.first.ordered_subject] }
  end

  test "busload carries strict loading onto polymorphic belongs_to" do
    @comment.update!(subject: @first)

    comment = Comment.where(id: @comment.id).strict_loading.busload(:subject).first

    assert_raises(ActiveRecord::StrictLoadingViolationError) { comment.subject.likes.to_a }
  end

  test "Busload::Preloader loads polymorphic belongs_to of every type, and their preloads, in one statement" do
    @comment.update!(subject: @first)
    other = @third.comments.create!(subject: @bob)
    none = @third.comments.create!
    same = @third.comments.create!(subject: @bob)
    comments = Comment.where(id: [@comment.id, other.id, none.id, same.id]).order(:id).to_a

    assert_queries_count(1) { Busload::Preloader.new(records: comments, associations: { subject: :likes }).call }
    assert_no_queries do
      assert_equal [@first, @bob, nil, @bob], comments.map(&:subject)
      assert_equal([1, 0], comments.first(2).map { |comment| comment.subject.likes.size })
      assert_same comments[1].subject, comments[3].subject
    end
  end

  test "Busload::Preloader loads a polymorphic belongs_to target once across owner models" do
    @comment.update!(subject: @first)
    owners = [Comment.find(@comment.id), PostNote.find(@comment.id)]

    assert_no_queries_match(/FROM "posts".+FROM "posts"/m) do
      Busload::Preloader.new(records: owners, associations: :subject).call
    end
    assert_no_queries { assert_equal [@first, @first], owners.map(&:subject) }
  end

  test "busload loads polymorphic belongs_to under polymorphic belongs_to" do
    @comment.update!(subject: Like.find_by!(likeable: @first))
    other = @third.comments.create!(subject: Like.find_by!(likeable: @alice))

    comments = Comment.where(id: [@comment.id, other.id]).order(:id).busload(subject: :likeable)

    assert_queries_count(3) { comments.load }
    assert_no_queries { assert_equal([@first, @alice], comments.map { |comment| comment.subject.likeable }) }
  end
end
