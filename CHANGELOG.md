# Changelog

All notable changes to this project will be documented in this file.

## [0.1.0] - 2026-08-20

### Added
- Initial release
- Relevance scorer using tag overlap (3pts), category match (2pts), title keyword overlap (1pt), recency penalty (−0.1/month)
- Injects top N results into `page.related_posts` for every post
- Configurable `count`, `min_score`, and `cross_collection` options
- Per-post opt-out via `related_posts: false` frontmatter
- Per-post manual override via `related_posts: [url, ...]` frontmatter
- 19 tests passing
