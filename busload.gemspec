# frozen_string_literal: true

require_relative "lib/busload/version"

Gem::Specification.new do |spec|
  spec.name = "busload"
  spec.version = Busload::VERSION
  spec.authors = ["Jason"]

  spec.summary = "Load many Active Record queries in a single SQL statement"
  spec.description = "Busload packs multiple Active Record reads (and later writes) into one " \
                     "CTE-based SQL statement and unpacks the results into the right records."
  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0"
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

  spec.add_dependency "activerecord", ">= 8.0"
end
