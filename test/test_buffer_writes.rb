# frozen_string_literal: true

require "test_helper"

class TestBufferWrites < BusloadTest
  test "sends every write in the block in one round trip when it ends" do
    assert_queries_count(1) do
      Busload.buffer_writes do
        Busload.insert_all(Post, [{ user_id: @bob.id, title: "Fourth" }])
        Busload.upsert_all(Post, [{ id: @first.id, title: "Updated" }])
        Busload.update_all(User.where(name: "Bob"), name: "Robert")
        Busload.delete_all(Comment.all)
      end
    end

    assert_equal %w[Updated Second Third Fourth], Post.order(:id).pluck(:title)
    assert_equal "Robert", @bob.reload.name
    assert_empty Comment.all
  end

  test "runs the writes in order, so later ones see earlier ones" do
    Busload.buffer_writes do
      Busload.insert_all(Post, [{ user_id: @bob.id, title: "Fourth" }])
      Busload.update_all(Post.where(title: "Fourth"), title: "Fifth")
      Busload.update_all(Post.where(title: "Fifth"), title: "Sixth")
    end

    assert_equal %w[First Second Third Sixth], Post.order(:id).pluck(:title)
  end

  test "updates and deletes the rows the relation matches, joins and limit included" do
    Busload.buffer_writes do
      Busload.update_all(Post.joins(:user).where(users: { name: "Alice" }).order(:id).limit(1), title: "Renamed")
      Busload.delete_all(Like.where(likeable: @alice))
    end

    assert_equal %w[Renamed Second Third], Post.order(:id).pluck(:title)
    assert_equal [@first], Like.all.map(&:likeable)
  end

  test "reads in the block see the database as it was" do
    Busload.buffer_writes do
      assert_nil Busload.delete_all(Comment.all)
      assert_equal 1, Comment.count
    end

    assert_equal 0, Comment.count
  end

  test "after_flush runs once the writes are sent, or right away outside a block" do
    counts = []

    Busload.buffer_writes do
      Busload.delete_all(Comment.all)
      Busload.after_flush { counts << Comment.count }
    end
    Busload.after_flush { counts << :now }

    assert_equal [0, :now], counts
  end

  test "writes nothing when the block raises" do
    assert_raises(RuntimeError) do
      Busload.buffer_writes do
        Busload.delete_all(Comment.all)
        raise "Nope"
      end
    end

    assert_equal 1, Comment.count
  end

  test "raises for nested blocks" do
    assert_raises(Busload::Error) { Busload.buffer_writes { Busload.buffer_writes { nil } } }
  end

  test "writes run right away outside a block" do
    assert_equal 1, Busload.update_all(User.where(name: "Bob"), name: "Robert")
    assert_equal 1, Busload.delete_all(Comment.all)
    assert_equal ["Fourth"], Busload.insert_all(Post, [{ title: "Fourth" }], returning: :title).rows.flatten
    assert_equal [[@bob.id]], Busload.upsert_all(User, [{ id: @bob.id, name: "Bobby" }]).rows
    assert_equal "Bobby", @bob.reload.name
  end

  test "buffering_writes? is true only inside a block" do
    assert_not Busload.buffering_writes?
    assert(Busload.buffer_writes { Busload.buffering_writes? })
    assert_not Busload.buffering_writes?
  end

  test "insert_all! raises on a duplicate when the writes are sent, writing nothing" do
    # The savepoint keeps the test's transaction usable after the error.
    assert_raises(ActiveRecord::RecordNotUnique) do
      Post.transaction(requires_new: true) do
        Busload.buffer_writes do
          assert_nil Busload.insert_all!(Post, [{ user_id: @bob.id, title: "Fourth" }])
          Busload.insert_all!(Post, [{ id: @first.id, title: "Duplicate" }])
        end
      end
    end

    assert_equal %w[First Second Third], Post.order(:id).pluck(:title)
  end

  test "insert_all! runs right away outside a block" do
    assert_equal ["Fourth"], Busload.insert_all!(Post, [{ title: "Fourth" }], returning: :title).rows.flatten
    assert_raises(ActiveRecord::RecordNotUnique) { Busload.insert_all!(Post, [{ id: @first.id, title: "Duplicate" }]) }
  end

  test "returns the block's value" do
    assert_equal(:done, Busload.buffer_writes { :done })
  end
end
