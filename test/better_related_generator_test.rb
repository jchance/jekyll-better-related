# frozen_string_literal: true

require "minitest/autorun"
require "set"
require_relative "../lib/jekyll/better_related_generator"

class BetterRelatedGeneratorTest < Minitest::Test
  # --- Helpers ---

  def make_post(title:, tags: [], categories: [], category: nil, date: Time.now, url: "/post/", content: "")
    data = {
      "title"      => title,
      "tags"       => tags,
      "categories" => categories,
      "date"       => date
    }
    data["category"] = category if category

    Struct.new(:data, :url, :content, :equal?) do
      def equal?(other)
        object_id == other.object_id
      end
    end.new(data, url, content)
  end

  def generator(config = {})
    g = Jekyll::BetterRelatedGenerator.new
    site_config = { "better_related" => config }
    posts_struct = Struct.new(:docs)
    collections = {}
    site = Struct.new(:config, :posts, :collections).new(site_config, posts_struct.new([]), collections)
    g.instance_variable_set(:@site, site)
    g.instance_variable_set(:@config, config)
    g
  end

  # --- Keyword tests ---

  def test_keywords_strips_stop_words
    g = generator
    kw = g.send(:keywords, "The Best Way to Build a Plugin")
    refute_includes kw, "the"
    refute_includes kw, "to"
    refute_includes kw, "a"
    assert_includes kw, "best"
    assert_includes kw, "way"
    assert_includes kw, "build"
    assert_includes kw, "plugin"
  end

  def test_keywords_strips_short_words
    g = generator
    kw = g.send(:keywords, "A to Z of SEO")
    refute_includes kw, "a"
    refute_includes kw, "to"
    refute_includes kw, "z"
    refute_includes kw, "of"
  end

  def test_keywords_lowercases
    g = generator
    kw = g.send(:keywords, "Downtown Revitalization")
    assert_includes kw, "downtown"
    assert_includes kw, "revitalization"
  end

  def test_keywords_strips_punctuation
    g = generator
    kw = g.send(:keywords, "Public-Private Partnerships: A Guide")
    assert_includes kw, "guide"
    assert_includes kw, "partnerships"
  end

  # --- Scoring tests ---

  def test_score_tag_overlap
    g = generator
    a = make_post(title: "A", tags: ["jekyll", "ruby"])
    b = make_post(title: "B", tags: ["jekyll", "ruby"])
    score = g.send(:score, a, b)
    assert_equal 6.0, score.round(2)  # 2 tags * 3pts each
  end

  def test_score_no_overlap_is_zero_before_penalty
    g = generator
    a = make_post(title: "Aardvark Facts", tags: ["animals"])
    b = make_post(title: "Zebra Stripes", tags: ["stripes"])
    score = g.send(:score, a, b)
    # No shared tags, cats, or title keywords — only penalty applies
    assert score <= 0
  end

  def test_score_category_match
    g = generator
    a = make_post(title: "A", tags: [], categories: ["tech"])
    b = make_post(title: "B", tags: [], categories: ["tech"])
    score = g.send(:score, a, b)
    assert_equal 2.0, score.round(2)
  end

  def test_score_singular_category_match
    g = generator
    a = make_post(title: "A", tags: [], category: "finance")
    b = make_post(title: "B", tags: [], category: "finance")
    score = g.send(:score, a, b)
    assert_equal 2.0, score.round(2)
  end

  def test_score_category_case_insensitive
    g = generator
    a = make_post(title: "A", category: "Finance")
    b = make_post(title: "B", category: "finance")
    score = g.send(:score, a, b)
    assert_equal 2.0, score.round(2)
  end

  def test_score_title_keyword_overlap
    g = generator
    a = make_post(title: "Downtown Revitalization Strategies")
    b = make_post(title: "Revitalization Planning for Downtown Boards")
    score = g.send(:score, a, b)
    # "downtown" + "revitalization" = 2 keywords * 1pt
    assert score >= 1.9
  end

  def test_score_recency_penalty_applied
    g = generator
    base = Time.now
    a = make_post(title: "A", tags: ["jekyll"], date: base)
    b = make_post(title: "B", tags: ["jekyll"], date: base - (60 * 60 * 24 * 60)) # 2 months ago
    score = g.send(:score, a, b)
    # 1 tag = 3pts, 2 months penalty = 2 * 0.1 = 0.2
    assert_in_delta 2.8, score, 0.05
  end

  def test_score_recent_posts_beat_old_identical_ones
    g = generator
    base = Time.now
    a  = make_post(title: "A", tags: ["jekyll"], date: base)
    b_recent = make_post(title: "B", tags: ["jekyll"], date: base - (60 * 60 * 24 * 10))
    b_old    = make_post(title: "C", tags: ["jekyll"], date: base - (60 * 60 * 24 * 365))
    score_recent = g.send(:score, a, b_recent)
    score_old    = g.send(:score, a, b_old)
    assert score_recent > score_old
  end

  def test_score_combined_signals
    g = generator
    a = make_post(title: "Downtown Finance Guide", tags: ["DDA", "finance"], category: "Public Finance")
    b = make_post(title: "Downtown Funding Guide", tags: ["DDA", "finance"], category: "Public Finance")
    score = g.send(:score, a, b)
    # 2 tags (6) + 1 category (2) + 2 keywords downtown+guide (2) = 10
    assert score >= 9.9
  end

  # --- Generator behavior tests ---

  def test_self_not_included_in_related
    g = generator("count" => 5)
    post = make_post(title: "Self", tags: ["jekyll"], url: "/self/")

    site_config = { "better_related" => { "count" => 5 } }
    posts_struct = Struct.new(:docs)
    site = Struct.new(:config, :posts, :collections).new(
      site_config,
      posts_struct.new([post]),
      {}
    )
    g.instance_variable_set(:@site, site)
    g.generate(site)

    assert_empty post.data["related_posts"]
  end

  def test_count_limits_results
    g = generator("count" => 2)
    posts = (1..10).map { |i| make_post(title: "Post #{i}", tags: ["jekyll"], url: "/post-#{i}/", date: Time.now - i * 3600) }

    site_config = { "better_related" => { "count" => 2 } }
    posts_struct = Struct.new(:docs)
    site = Struct.new(:config, :posts, :collections).new(
      site_config,
      posts_struct.new(posts),
      {}
    )
    g.instance_variable_set(:@site, site)
    g.generate(site)

    posts.each do |post|
      assert post.data["related_posts"].size <= 2
    end
  end

  def test_min_score_filters_irrelevant
    posts = [
      make_post(title: "Jekyll Tips", tags: ["jekyll"], url: "/a/"),
      make_post(title: "Cooking Recipes", tags: ["food"], url: "/b/",
                date: Time.now - (60 * 60 * 24 * 365 * 5)) # 5 years ago, no shared signals
    ]

    site_config = { "better_related" => { "count" => 3, "min_score" => 2.0 } }
    posts_struct = Struct.new(:docs)
    site = Struct.new(:config, :posts, :collections).new(
      site_config,
      posts_struct.new(posts),
      {}
    )

    g = Jekyll::BetterRelatedGenerator.new
    g.instance_variable_set(:@site, site)
    g.instance_variable_set(:@config, site_config["better_related"])
    g.generate(site)

    related = posts[0].data["related_posts"]
    refute_includes related, posts[1]
  end

  def test_opt_out_via_false_frontmatter
    post = make_post(title: "Opt Out", tags: ["jekyll"], url: "/opt-out/")
    post.data["related_posts"] = false

    other = make_post(title: "Other", tags: ["jekyll"], url: "/other/")

    site_config = { "better_related" => {} }
    posts_struct = Struct.new(:docs)
    site = Struct.new(:config, :posts, :collections).new(
      site_config,
      posts_struct.new([post, other]),
      {}
    )

    g = Jekyll::BetterRelatedGenerator.new
    g.instance_variable_set(:@site, site)
    g.instance_variable_set(:@config, {})
    g.generate(site)

    # Should remain false (untouched)
    assert_equal false, post.data["related_posts"]
  end

  def test_manual_override_resolves_urls
    target = make_post(title: "Target", url: "/target/")
    post   = make_post(title: "Source", url: "/source/")
    post.data["related_posts"] = ["/target/"]

    site_config = { "better_related" => {} }
    posts_struct = Struct.new(:docs)
    site = Struct.new(:config, :posts, :collections).new(
      site_config,
      posts_struct.new([post, target]),
      {}
    )

    g = Jekyll::BetterRelatedGenerator.new
    g.instance_variable_set(:@site, site)
    g.instance_variable_set(:@config, {})
    g.generate(site)

    assert_equal [target], post.data["related_posts"]
  end

  def test_tags_case_insensitive
    g = generator
    a = make_post(title: "A", tags: ["Jekyll"])
    b = make_post(title: "B", tags: ["jekyll"])
    score = g.send(:score, a, b)
    assert score >= Jekyll::BetterRelatedGenerator::TAG_WEIGHT - 0.1
  end
end
