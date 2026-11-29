# jekyll-better-related

A Jekyll plugin that scores your posts against each other and gives each post a list of related posts. Jekyll's built-in `site.related_posts` just returns the most recent posts, and this plugin gives you something better to use in its place.

[![Gem Version](https://badge.fury.io/rb/jekyll-better-related.svg)](https://rubygems.org/gems/jekyll-better-related)

## Why?

Jekyll's `site.related_posts` is just the N most recently published posts. It has nothing to do with the current post's content. `jekyll-better-related` scores every candidate post on shared tags, categories, and title keywords, with a small recency penalty, so readers get posts that are relevant to what they're reading. The plugin sets `page.related_posts`. It leaves `site.related_posts` alone, so a theme that reads `site.related_posts` keeps showing the recent-posts list until you change it to `page.related_posts`.

## How It Scores

| Signal | Points |
|---|---|
| Shared tag | +3 per tag |
| Shared category | +2 |
| Shared title keyword | +1 per word |
| Age difference | −0.1 per 30 days, capped (see `max_recency_penalty`) |

Tags and categories are matched case-insensitively, and numbers or booleans in front matter (`tags: [2024]`) are treated as text. Blank values are ignored. Title keywords can be in any language. Common English stop words and words under three characters are excluded.

Results are ordered by score, then by date (newest first), then by URL, so a build always gives the same lists.

## Installation

Add to your `Gemfile`:

```ruby
gem "jekyll-better-related"
```

Add to `plugins:` in `_config.yml`:

```yaml
plugins:
  - jekyll-better-related
```

## Configuration

All settings are optional. Defaults are shown:

```yaml
better_related:
  count: 3                 # max related posts to surface
  min_score: 1             # minimum relevance score; 0 disables threshold
  cross_collection: false  # include documents from other collections
  max_recency_penalty: 1.0 # most points the age difference can subtract
```

`max_recency_penalty` stops old posts from falling out of the results just because they're old. At 1.0, two posts that share one tag (3 points) always score at least 2, so they pass the default `min_score` of 1 at any age. Set it to `false` to remove the cap, which is how 0.1.0 behaved: without it, one shared tag stopped qualifying after about 20 months.

`cross_collection` only pulls in collections that have `output: true`, since documents in other collections have no page to link to. Only posts get a `related_posts` list.

## Template Usage

The plugin injects results into `page.related_posts` for every post. Use it in your layout:

```liquid
{% if page.related_posts and page.related_posts.size > 0 %}
  <h2>Related Posts</h2>
  <ul>
    {% for post in page.related_posts %}
      <li><a href="{{ post.url }}">{{ post.title }}</a></li>
    {% endfor %}
  </ul>
{% endif %}
```

For a post that gets scored, `page.related_posts` is an Array and may be empty. For a post with `related_posts: false` it stays `false`, and on pages that aren't posts it isn't set. The `{% if page.related_posts and page.related_posts.size > 0 %}` check above covers all three.

## Per-Post Frontmatter Options

### Opt out entirely

```yaml
related_posts: false
```

### Manual override

Supply an explicit list of URLs (relative to site root). The plugin looks them up among the same documents it scores, so a trailing slash is optional, and skips scoring. An entry that matches nothing is skipped with a warning in the build log:

```yaml
related_posts:
  - /2024/01/some-post/
  - /2024/02/another-post/
```

## Development

```bash
bundle install
bundle exec rake
```

## GitHub Pages / Safe Mode

This plugin uses a custom Generator and cannot run in GitHub Pages' safe mode. Use a CI/CD build step (GitHub Actions, Cloudflare Pages, etc.) to build and deploy.

## License

[MIT](LICENSE.txt) © Jason Chance
