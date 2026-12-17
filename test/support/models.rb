# frozen_string_literal: true

class User < ActiveRecord::Base
  has_many :posts
  has_many :comments, through: :posts
  has_many :nice_comments, -> { where(body: "Nice") }, through: :posts, source: :comments
  has_many :commented_posts, through: :comments, source: :post
  has_many :mentions, as: :subject, class_name: "Comment"
  has_many :mentioning_posts, through: :mentions, source: :post
  has_many :post_likes, through: :posts, source: :likes
  has_many :first_posts, -> { where(title: "First") }, class_name: "Post"
  has_many :first_post_comments, through: :first_posts, source: :comments
  has_one :latest_post, -> { order(id: :desc) }, class_name: "Post"
  has_many :likes, as: :likeable
  has_many :posts_with_an_association_name_long_enough_to_go_past_the_limit, class_name: "Post"
end

class Post < ActiveRecord::Base
  belongs_to :user
  has_many :comments
  has_many :notes, class_name: "PostNote", inverse_of: :post
  has_many :links
  has_many :likes, as: :likeable
  has_many :mentioned_users, through: :comments, source: :subject, source_type: "User"
end

class Comment < ActiveRecord::Base
  belongs_to :post
  has_one :author, through: :post, source: :user
  belongs_to :subject, polymorphic: true, optional: true
  belongs_to :ordered_subject, -> { order(:id) }, polymorphic: true, foreign_key: :subject_id,
                                                  foreign_type: :subject_type, optional: true
end

# Polymorphic types name its base class, Post.
class FeaturedPost < Post
end

# A comment whose callback reads its post, as callbacks that read the parent do.
class PostNote < ActiveRecord::Base
  self.table_name = "comments"
  belongs_to :post
  belongs_to :subject, polymorphic: true, optional: true
  after_find { post }
end

# Its post_id is a string, so its key type doesn't match posts.id.
class Link < ActiveRecord::Base
  belongs_to :post
end

class Like < ActiveRecord::Base
  belongs_to :likeable, polymorphic: true
end

class Group < ActiveRecord::Base
  has_and_belongs_to_many :users
end

# Uses its own connection pool, as a model on another database would.
class OtherDatabaseRecord < ActiveRecord::Base
  self.abstract_class = true
  establish_connection(ActiveRecord::Base.connection_db_config)
end

class OtherDatabaseUser < OtherDatabaseRecord
  self.table_name = "users"
end

# Uses PostGIS's adapter, which subclasses Active Record's PostgreSQL adapter.
class PostGISRecord < ActiveRecord::Base
  self.abstract_class = true
  establish_connection(ActiveRecord::Base.connection_db_config.configuration_hash.merge(adapter: "postgis"))
end

class PostGISUser < PostGISRecord
  self.table_name = "users"
end
