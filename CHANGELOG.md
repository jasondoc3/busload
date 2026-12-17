## [Unreleased]

## [0.2.0] - 2026-12-16

- `has_many :through`, `has_one :through` and `has_and_belongs_to_many` load in the same query, hop by hop. The association they go through stays loaded too, where Active Record leaves a collection one unloaded
- Polymorphic `belongs_to` loads, with its preloads, in one more query for every type, not one per type, or in the same query when preloaded with `Busload::Preloader`
- Fixed `Busload::Preloader` raising for preloads it leaves to Active Record when their nested preloads are an array with a hash in it, like `{ comments: [:post, { subject: :likes }] }`

## [0.1.3] - 2026-12-03

- Fixed slow loads of rows with long values that need no quoting, such as base64-encoded ciphertext
- Associations Active Record loads instead, such as polymorphic ones, reuse the records Busload loaded
- Associations Active Record loads instead load in one query when several relations of a model need them

## [0.1.2] - 2026-12-01

- Fixed error for associations whose key column types differ
- Fixed `Busload::Preloader` skipping nested preloads under associations already loaded

## [0.1.1] - 2026-11-30

- Fixed error for deeply nested or long-named preloads

## [0.1.0] - 2026-11-30

- Initial release
