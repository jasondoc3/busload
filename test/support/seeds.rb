# frozen_string_literal: true

alice = User.create!(name: "Alice", settings: { "theme" => "dark" }, scores: [1, 2], balance: "1.5")
bob = User.create!(name: "Bob")

first = alice.posts.create!(title: "First")
alice.posts.create!(title: "Second")
bob.posts.create!(title: "Third")

first.comments.create!(body: "Nice")
Like.create!(likeable: first)
Like.create!(likeable: alice)
