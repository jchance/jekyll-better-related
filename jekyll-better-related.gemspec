# frozen_string_literal: true

require_relative "lib/jekyll-better-related/version"

Gem::Specification.new do |spec|
  spec.name          = "jekyll-better-related"
  spec.version       = JekyllBetterRelated::VERSION
  spec.authors       = ["Jason Chance"]
  spec.email         = ["jason@jasonchance.com"]

  spec.summary       = "Relevance-scored related posts for Jekyll, available as page.related_posts."
  spec.description   = "jekyll-better-related scores every post against the others on shared tags, categories and title keywords, minus a capped recency penalty, and sets the best matches as page.related_posts. It does not change Jekyll's built-in site.related_posts, so layouts need to read page.related_posts."
  spec.homepage      = "https://github.com/jchance/jekyll-better-related"
  spec.license       = "MIT"
  spec.required_ruby_version = ">= 3.0"

  spec.metadata["homepage_uri"]    = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage
  spec.metadata["changelog_uri"]   = "#{spec.homepage}/blob/main/CHANGELOG.md"

  spec.files = Dir["{lib}/**/*", "LICENSE.txt", "README.md", "CHANGELOG.md"]
  spec.require_paths = ["lib"]

  spec.add_dependency "jekyll", ">= 3.7", "< 5.0"
end
