# frozen_string_literal: true

require_relative "lib/jekyll-better-related/version"

Gem::Specification.new do |spec|
  spec.name          = "jekyll-better-related"
  spec.version       = JekyllBetterRelated::VERSION
  spec.authors       = ["Jason Chance"]
  spec.email         = ["jason@jasonchance.com"]

  spec.summary       = "Relevance-scored related posts for Jekyll — because the built-in is useless."
  spec.description   = "jekyll-better-related replaces Jekyll's built-in related_posts (which is just recency) with a proper relevance scorer using tag overlap, category match, and title keyword overlap. Drop-in replacement — no theme changes required."
  spec.homepage      = "https://github.com/jchance/jekyll-better-related"
  spec.license       = "MIT"
  spec.required_ruby_version = ">= 2.7.0"

  spec.metadata["homepage_uri"]    = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"]   = "#{spec.homepage}/blob/main/CHANGELOG.md"

  spec.files = Dir["{lib}/**/*", "LICENSE.txt", "README.md", "CHANGELOG.md"]
  spec.require_paths = ["lib"]

  spec.add_dependency "jekyll", ">= 3.7", "< 5.0"
end
