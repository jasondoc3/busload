# Busload

<p align="center"><img src=".github/busload.svg" width="380" alt="A yellow bus full of small, smiling passengers"></p>

Busload puts Active Record work that would take many queries into one SQL statement, with a CTE for each piece. Today that means loading relations and their preloads:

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

`eager_load`, and `includes` that becomes a JOIN, load as a JOIN inside the relation's CTE.

Some preloads can't be planned before the statement runs. Active Record loads these afterwards, as it normally would, and Busload logs why at debug level:

- polymorphic `belongs_to`
- associations through other associations
- scopes that take the owner as an argument
- composite keys
- preloads under a relation that's eager loaded or has a custom `select`

## Development

```bash
docker compose up -d   # PostgreSQL on 127.0.0.1:55432
bundle exec rake       # tests and RuboCop
bin/console            # a development database with sample models and data
```

## License

The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
