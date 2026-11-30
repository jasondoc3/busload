# Busload

<p align="center"><img src=".github/busload.svg" width="380" alt="A yellow bus full of small, smiling passengers"></p>

Busload puts Active Record work that would take many queries into one round trip to the database:

```ruby
User.active.busload(posts: :comments)
# One query instead of three:
# WITH "busload_0" AS (SELECT users.* ...),
#      "busload_0/posts" AS (SELECT posts.* ... WHERE user_id IN (SELECT id FROM "busload_0")),
#      "busload_0/posts/comments" AS (SELECT comments.* ... WHERE post_id IN (SELECT id FROM "busload_0/posts"))
# SELECT ...

Busload.buffer_writes do
  Busload.insert_all(Post, rows)
  Busload.update_all(User.where(active: false), archived: true)
end
# One round trip instead of two:
# INSERT INTO posts ...; UPDATE users SET archived = TRUE WHERE id IN (...)
```

## Requirements

- Ruby 4.0+
- Active Record 8.0+
- PostgreSQL

## Installation

Busload hasn't been released yet.

## Usage

### Loading

`busload` loads a relation and everything it preloads in one SQL statement, with a CTE for the relation and one for each preload, and returns the relation loaded:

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

It works on any relation, including an association's:

```ruby
user.posts.busload(:comments)
```

#### preload

Arguments to `busload` are preloaded, as with `preload`. With no arguments, it uses the preloads already on the relation:

```ruby
User.active.busload(:profile, posts: :comments)
User.active.preload(:profile, posts: :comments).busload
```

#### includes

`includes` that preloads loads like `preload`. `includes` that becomes a JOIN, because the query references the included table, loads like `eager_load`:

```ruby
User.active.includes(:posts).busload
User.active.includes(:posts).where(posts: { published: true }).busload
```

#### eager_load

`eager_load` stays a JOIN, inside the relation's CTE:

```ruby
User.active.eager_load(:posts).busload
```

Preloads under an eager-loaded relation are loaded by Active Record afterwards.

#### Several relations

`Busload.load` loads several relations, with their preloads, in one statement and returns them, loaded, in order:

```ruby
users, posts, tags = Busload.load(User.active.preload(:posts), Post.recent, Tag.popular)
```

#### Limitations

Some preloads can't be planned before the statement runs. Active Record loads these afterwards, as it normally would, and Busload logs why at debug level:

- polymorphic `belongs_to`
- associations through other associations
- scopes that take the owner as an argument
- composite keys
- preloads under a relation that's eager loaded or has a custom `select`

### Bulk writes

Jobs like imports and syncs often make several bulk writes in a row, across tables, and wait on a round trip to the database for each. Buffering sends them all in one trip, as one transaction.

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

Outside the block, they run immediately and return what Active Record returns.

Until the block ends, nothing is written:

- Buffered writes return `nil`. Work that needs the written rows goes in `Busload.after_flush`, which runs once they're sent.
- Reads in the block see the database as it was.
- If the block raises, nothing is written.
- Blocks can't be nested.

Code that needs the written rows, wherever it is in the block, can wait for them with `Busload.after_flush`. Outside a block, it runs immediately:

```ruby
class ImportPosts
  def call(rows)
    Busload.insert_all(Post, rows)
    Busload.after_flush { NotifySubscribersJob.perform_later }
  end
end

ImportPosts.new.call(rows)                            # inserts, then enqueues the job
Busload.buffer_writes { ImportPosts.new.call(rows) }  # enqueues the job once the insert is sent
```

## Development

```bash
docker compose up -d   # PostgreSQL on 127.0.0.1:55432
bundle exec rake       # tests and RuboCop
bin/console            # a development database with sample models and data
```

## License

The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
