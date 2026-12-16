# frozen_string_literal: true

ActiveRecord::Schema.verbose = false

ActiveRecord::Schema.define do
  create_table :users, force: :cascade do |t|
    t.string :name
    t.jsonb :settings
    t.integer :scores, array: true
    t.decimal :balance, precision: 30, scale: 10
    t.timestamps
  end

  create_table :posts, force: :cascade do |t|
    t.string :type
    t.references :user
    t.string :title
    t.jsonb :metadata
    t.string :tags, array: true
    t.binary :blob
  end

  create_table :comments, force: :cascade do |t|
    t.references :post
    t.references :subject, polymorphic: true
    t.string :body
  end

  create_table(:links, force: :cascade) { |t| t.string :post_id }

  create_table(:likes, force: :cascade) { |t| t.references :likeable, polymorphic: true }

  create_table :groups, force: :cascade

  create_join_table :groups, :users, force: :cascade
end
