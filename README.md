# Busload

<p align="center"><img src=".github/busload.svg" width="380" alt="A yellow bus full of small, smiling passengers"></p>

Busload puts Active Record work that would take many queries into one round trip to the database. A relation and everything it preloads load in one SQL statement:

```ruby
users = User.active.busload(posts: :comments)
```

```sql
WITH
  "busload_0" AS (
    SELECT users.*
    FROM users
    WHERE active
  ),
  "busload_0/posts" AS (
    SELECT posts.*
    FROM posts
    WHERE user_id IN (SELECT id FROM "busload_0")
  ),
  "busload_0/posts/comments" AS (
    SELECT comments.*
    FROM comments
    WHERE post_id IN (SELECT id FROM "busload_0/posts")
  )
SELECT ...
```

Busload needs Active Record 8+, Ruby 4+ and PostgreSQL.

## Installation

Busload hasn't been released yet.

## Usage

### Loading

`busload` works like `preload`, but loads the relation and everything it preloads at once, and returns the relation loaded. With no arguments, it uses the preloads already on the relation:

```ruby
User.active.busload(:profile, posts: :comments)
User.active.includes(:posts).busload
user.posts.busload(:comments)
```

`Busload.load` loads several relations in one statement and returns them, loaded, in order:

```ruby
users, posts, tags = Busload.load(User.active.preload(:posts), Post.recent, Tag.popular)
```

`eager_load`, and `includes` that becomes a JOIN, stay a JOIN.

Some preloads can't be planned before the statement runs. Active Record loads these afterwards, as it normally would, and Busload logs why at debug level:

- polymorphic `belongs_to`
- associations through other associations
- scopes that take the owner as an argument
- composite keys
- preloads under a relation that's eager loaded or has a custom `select`

### Bulk writes

`Busload.insert_all`, `upsert_all`, `update_all` and `delete_all` take the same arguments as Active Record's, plus the model or relation first. Inside `Busload.buffer_writes`, from anywhere in the code the block calls, they're held and sent together, in order, when the block ends:

```ruby
Busload.buffer_writes do
  Busload.insert_all(Post, rows)
  Busload.upsert_all(Tag, tags, unique_by: :name)
  Busload.update_all(User.where(active: false), archived: true)
  Busload.delete_all(Session.where(expires_at: ...Time.current))
end
```

```sql
INSERT INTO posts ...;
INSERT INTO tags ... ON CONFLICT (name) DO UPDATE ...;
UPDATE users SET archived = TRUE WHERE id IN (...);
DELETE FROM sessions WHERE id IN (...)
```

Postgres runs statements sent together as one transaction.

Outside the block, they run right away and return what Active Record returns.

Until the block ends, nothing is written:

- Buffered writes return `nil`. Work that needs the written rows goes in `Busload.after_flush`, which runs once they're sent.
- Reads in the block see the database as it was.
- If the block raises, nothing is written.
- Blocks can't be nested.

## Development

```bash
docker compose up -d   # PostgreSQL on 127.0.0.1:55432
bundle exec rake       # tests and RuboCop
bin/console            # a development database with sample models and data
```

## License

The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
