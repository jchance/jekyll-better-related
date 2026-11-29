# frozen_string_literal: true

require "minitest/autorun"
require "set"
require_relative "../lib/jekyll-better-related"

# Compares the indexed implementation against a deliberately naive reference
# scorer (every pair, nothing cached) on a few hundred synthetic posts.
class BetterRelatedEquivalenceTest < Minitest::Test
  Doc = Struct.new(:data, :url)
  Site = Struct.new(:config, :posts, :collections)
  Posts = Struct.new(:docs)

  G = Jekyll::BetterRelatedGenerator
  DAY = 60 * 60 * 24

  TAGS = ["ruby", "Jekyll", "JEKYLL", "css", "html", "ci", "2024", "2025", "seo", "nonprofit",
          "grants", "data", "maps", "api", "testing", "perf", "design", "writing", "events",
          "budget", "café", "東京", 42, 3.5, true, false, nil, ""].freeze
  CATS = %w[Tech Writing Civic Notes tech WRITING Life].freeze
  WORDS = %w[downtown revitalization strategies planning guide boards ruby jekyll plugin
             performance related posts building lessons nonprofit grants funding city
             café überraschung заголовок статьи 東京タワー the and for with 2024].freeze

  def synthetic_posts(n, seed)
    rng = Random.new(seed)
    base = Time.utc(2026, 1, 1)
    Array.new(n) do |i|
      title = Array.new(rng.rand(1..6)) { WORDS[rng.rand(WORDS.size)] }.join(" ")
      title = title.capitalize if rng.rand < 0.5
      data = {
        "title" => title,
        "tags" => Array.new(rng.rand(0..4)) { TAGS[rng.rand(TAGS.size)] },
        "categories" => Array.new(rng.rand(0..2)) { CATS[rng.rand(CATS.size)] }
      }
      data["category"] = CATS[rng.rand(CATS.size)] if rng.rand < 0.3
      # Few distinct dates so ties are common; some posts have no date.
      data["date"] = base - (rng.rand(0..40) * 30 * DAY) unless rng.rand < 0.05
      Doc.new(data, "/p/#{rng.rand(10_000)}/#{i}/")
    end
  end

  # --- reference implementation: straightforward, per pair, no caching ---

  def ref_list(value)
    Array(value).flatten.map { |v| v.nil? ? "" : v.to_s.strip.downcase }.reject(&:empty?).uniq
  end

  def ref_scalar(value)
    value = value.first if value.is_a?(Array)
    return nil if value.nil?

    s = value.to_s.strip.downcase
    s.empty? ? nil : s
  end

  def ref_keywords(title)
    title.downcase.gsub(/[^\p{L}\p{M}\p{N}\s]/, " ").split
         .reject { |w| G::STOP_WORDS.include?(w) || w.length < 3 }.uniq
  end

  def ref_score(a, b, cap)
    s = 0.0
    s += (ref_list(a.data["tags"]) & ref_list(b.data["tags"])).size * 3
    s += (ref_list(a.data["categories"]) & ref_list(b.data["categories"])).size * 2
    ca = ref_scalar(a.data["category"])
    s += 2 if ca && ca == ref_scalar(b.data["category"])
    s += (ref_keywords(a.data["title"].to_s) & ref_keywords(b.data["title"].to_s)).size * 1
    if a.data["date"] && b.data["date"]
      months = (a.data["date"].to_time - b.data["date"].to_time).abs / (60 * 60 * 24 * 30)
      s -= [months * 0.1, cap].min
    end
    s
  end

  def ref_related(posts, post, count, min_score, cap)
    posts.reject { |c| c.equal?(post) }
         .map { |c| [c, ref_score(post, c, cap)] }
         .select { |_, s| s >= min_score }
         .sort_by { |c, s| [-s, c.data["date"] ? -c.data["date"].to_time.to_f : Float::INFINITY, c.url] }
         .first(count)
         .map(&:first)
  end

  def check(n, seed, config, cap)
    posts = synthetic_posts(n, seed)
    expected = posts.map do |p|
      ref_related(posts, p, (config["count"] || 3).to_i, (config["min_score"] || 1).to_f, cap)
    end
    G.new.generate(Site.new({ "better_related" => config }, Posts.new(posts), {}))
    posts.each_with_index do |p, i|
      assert_equal expected[i].map(&:url), p.data["related_posts"].map(&:url),
                   "related list differs for #{p.url} (config #{config})"
    end
    assert(expected.any? { |e| !e.empty? }, "synthetic data should produce some matches")
  end

  def test_default_config_matches_reference
    check(300, 1, {}, G::DEFAULT_MAX_RECENCY_PENALTY || Float::INFINITY)
  end

  def test_site_config_from_real_world_matches_reference
    check(300, 2, { "count" => 4, "min_score" => 1 }, 1.0)
  end

  def test_uncapped_matches_reference
    check(250, 3, { "count" => 5, "min_score" => 1, "max_recency_penalty" => false }, Float::INFINITY)
  end

  def test_custom_cap_and_high_threshold_match_reference
    check(250, 4, { "count" => 6, "min_score" => 2.5, "max_recency_penalty" => 0.4 }, 0.4)
  end

  def test_zero_and_negative_min_score_scan_everything
    check(120, 5, { "count" => 5, "min_score" => 0 }, 1.0)
    check(120, 6, { "count" => 5, "min_score" => -0.5, "max_recency_penalty" => 0.3 }, 0.3)
  end

  def test_pair_score_matches_reference
    posts = synthetic_posts(60, 7)
    g = G.new
    g.generate(Site.new({ "better_related" => {} }, Posts.new(posts), {}))
    cap = G::DEFAULT_MAX_RECENCY_PENALTY || Float::INFINITY
    posts.each_cons(2) do |a, b|
      assert_in_delta ref_score(a, b, cap), g.send(:score, a, b), 1e-9
    end
  end
end
