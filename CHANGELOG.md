# Changelog

All notable changes to this project will be documented in this file.

## [0.2.0] - 2026-11-28

### Fixed
- Numeric and boolean front matter values in `tags`, `categories` and `category` (for example `tags: [2024]` or `tags: [yes]`) no longer raise `NoMethodError` and fail the build. Values are converted to text; nil and blank entries are ignored.
- Related lists are now ordered by score, then date (newest first), then URL, so ties come out the same on every build.
- `cross_collection: true` skips collections with `output: false`, which have no pages to link to.
- Manual `related_posts:` overrides now resolve against the same documents the scorer uses (including cross-collection ones), accept URLs with or without a trailing slash, and log a warning for entries that match nothing.
- Title keywords are Unicode-aware, so non-ASCII titles (accents, Cyrillic, CJK) now contribute to scores. Titles with accented letters tokenise differently than before.
- Added the missing `require "set"`.

### Changed
- Scoring is much faster. Tags, categories, keywords and dates are computed once per document, and an inverted index means only posts that share a term are scored. In a benchmark with 850 posts, build time for the plugin went from 6.3 to 6.8 s down to 0.1 to 0.35 s depending on how much the posts' tags overlap.
- **Behaviour change:** the recency penalty is now capped at 1.0 point by default (new `max_recency_penalty` option). Previously it was unbounded, so a post sharing one tag fell below the default `min_score` of 1 after about 20 months. Results can change for sites with older posts. Set `max_recency_penalty: false` to restore the 0.1.0 behaviour.
- Raised the minimum Ruby version to 3.0.
- README now documents the real defaults (`count` is 3), says that `page.related_posts` stays `false` for opted-out posts and is unset on non-posts, and says the plugin does not replace `site.related_posts`. The gemspec description no longer calls it a drop-in replacement.

### Added
- `max_recency_penalty` option.
- `Rakefile` (`bundle exec rake` runs the tests) and a GitHub Actions workflow for Ruby 3.1, 3.2 and 3.3.
- Tests: non-string front matter, penalty cap, tie order, collections, overrides, Unicode titles, and a comparison against a naive reference scorer on synthetic posts.

## [0.1.0] - 2026-08-20

### Added
- Initial release
- Relevance scorer using tag overlap (3pts), category match (2pts), title keyword overlap (1pt), recency penalty (−0.1/month)
- Injects top N results into `page.related_posts` for every post
- Configurable `count`, `min_score`, and `cross_collection` options
- Per-post opt-out via `related_posts: false` frontmatter
- Per-post manual override via `related_posts: [url, ...]` frontmatter
- 19 tests passing
