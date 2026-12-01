# frozen_string_literal: true

require_relative "lib/busload/version"

Gem::Specification.new do |spec|
  spec.name = "busload"
  spec.version = Busload::VERSION
  spec.authors = ["Jason Dougherty"]

  spec.summary = "Many Active Record queries in one SQL statement"
  spec.description = "Busload puts Active Record work that would take many queries into one round " \
                     "trip: relations load with their preloads in one statement, and bulk writes " \
                     "are sent together."
  spec.homepage = "https://github.com/jasondoc3/busload"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2"
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"] = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"

  # Specify which files should be added to the gem when it is released.
  # The `git ls-files -z` loads the files in the RubyGem that have been added into git.
  gemspec = File.basename(__FILE__)
  spec.files = IO.popen(%w[git ls-files -z], chdir: __dir__, err: IO::NULL) do |ls|
    ls.readlines("\x0", chomp: true).reject do |f|
      (f == gemspec) ||
        f.start_with?(*%w[bin/ Gemfile test/ .github/ .rubocop.yml compose.yaml])
    end
  end
  spec.bindir = "exe"
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]

  spec.add_dependency "activerecord", ">= 8.0", "< 9"
end
