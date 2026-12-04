## [Unreleased]

- Fixed slow loads of rows with long values that need no quoting, such as base64-encoded ciphertext

## [0.1.2] - 2026-12-01

- Fixed error for associations whose key column types differ
- Fixed `Busload::Preloader` skipping nested preloads under associations already loaded

## [0.1.1] - 2026-11-30

- Fixed error for deeply nested or long-named preloads

## [0.1.0] - 2026-11-30

- Initial release
