# frozen_string_literal: true

require "minitest/autorun"
require "minitest/mock"
require "set"
require "time"
require_relative "../lib/jekyll-better-related"

# Behaviour tests for 0.2.0: non-string front matter, bounded recency penalty,
# deterministic ordering, candidate pool handling and Unicode keywords.
class BetterRelatedBehaviourTest < Minitest::Test
  FakeDoc = Struct.new(:data, :url)
  FakeSite = Struct.new(:config, :posts, :collections)
  FakePosts = Struct.new(:docs)

  class FakeCollection
    attr_reader :label, :docs

    def initialize(label, docs, output: true)
      @label = label
      @docs = docs
      @output = output
    end

    def write?
      @output
    end
  end

  DAY = 60 * 60 * 24
  BASE = Time.utc(2026, 1, 1)

  def doc(title, url, tags: [], categories: [], category: nil, date: BASE, extra: {})
    data = { "title" => title, "tags" => tags, "categories" => categories, "date" => date }
    data["category"] = category unless category.nil?
    FakeDoc.new(data.merge(extra), url)
  end

  def run_generator(posts, config = {}, collections = {})
    site = FakeSite.new({ "better_related" => config }, FakePosts.new(posts), collections)
    Jekyll::BetterRelatedGenerator.new.tap { |g| g.generate(site) }
    posts
  end

  # --- 1. non-string tags and categories ---

  def test_numeric_and_boolean_tags_do_not_raise
    a = doc("Alpha", "/a/", tags: [2024, true, "x"])
    b = doc("Beta", "/b/", tags: ["2024", "true", nil, "", "  "])
    run_generator([a, b], "min_score" => 1)
    assert_equal [b], a.data["related_posts"]
    assert_equal [a], b.data["related_posts"]
  end

  def test_numeric_categories_and_category_do_not_raise
    a = doc("Alpha", "/a/", categories: [2024, false], category: 7)
    b = doc("Beta", "/b/", categories: ["2024"], category: "7")
    run_generator([a, b], "min_score" => 1)
    assert_equal [b], a.data["related_posts"]
  end

  def test_scalar_tags_value_is_accepted
    a = doc("Alpha", "/a/", tags: 2024)
    b = doc("Beta", "/b/", tags: 2024)
    run_generator([a, b])
    assert_equal [b], a.data["related_posts"]
  end

  def test_blank_tags_never_match
    a = doc("Alpha", "/a/", tags: ["", nil], categories: [""], category: "")
    b = doc("Beta", "/b/", tags: ["", nil], categories: [""], category: "")
    run_generator([a, b])
    assert_empty a.data["related_posts"]
  end

  # --- 3. recency penalty cap ---

  def three_years_apart
    [doc("Alpha", "/a/", tags: ["ruby"], date: BASE),
     doc("Beta", "/b/", tags: ["ruby"], date: BASE - (3 * 365 * DAY))]
  end

  def test_single_shared_tag_survives_default_min_score_at_any_age
    a, b = three_years_apart
    run_generator([a, b], "count" => 4, "min_score" => 1)
    assert_equal [b], a.data["related_posts"]
  end

  def test_default_cap_constant_is_applied
    a, b = three_years_apart
    g = Jekyll::BetterRelatedGenerator.new
    g.generate(FakeSite.new({}, FakePosts.new([a, b]), {}))
    cap = Jekyll::BetterRelatedGenerator::DEFAULT_MAX_RECENCY_PENALTY
    assert_in_delta 3 - cap, g.send(:score, a, b), 1e-9
  end

  def test_max_recency_penalty_can_be_lowered
    a, b = three_years_apart
    run_generator([a, b], "min_score" => 2.4, "max_recency_penalty" => 0.5)
    assert_equal [b], a.data["related_posts"]
    a, b = three_years_apart
    run_generator([a, b], "min_score" => 2.4, "max_recency_penalty" => 1)
    assert_empty a.data["related_posts"]
  end

  def test_max_recency_penalty_false_restores_unbounded_penalty
    a, b = three_years_apart
    run_generator([a, b], "min_score" => 1, "max_recency_penalty" => false)
    assert_empty a.data["related_posts"]
  end

  def test_penalty_below_cap_is_unchanged
    a = doc("Alpha", "/a/", tags: ["ruby"], date: BASE)
    b = doc("Beta", "/b/", tags: ["ruby"], date: BASE - (60 * DAY))
    g = Jekyll::BetterRelatedGenerator.new
    g.generate(FakeSite.new({}, FakePosts.new([a, b]), {}))
    assert_in_delta 3 - 0.2, g.send(:score, a, b), 1e-9
  end

  # --- 4. deterministic ties ---

  def test_ties_break_by_date_desc_then_url
    src = doc("Source", "/src/", tags: ["t"], date: BASE)
    older = doc("Older", "/m/", tags: ["t"], date: BASE - (400 * DAY))
    newer_b = doc("Newer B", "/b/", tags: ["t"], date: BASE - (400 * DAY))
    # Capped penalty: all three tie on score; order is date desc, then URL.
    newest = doc("Newest", "/z/", tags: ["t"], date: BASE - (390 * DAY))
    run_generator([src, older, newer_b, newest], "count" => 3, "min_score" => 1,
                  "max_recency_penalty" => 0.5)
    assert_equal ["/z/", "/b/", "/m/"], src.data["related_posts"].map(&:url)
  end

  def test_order_does_not_depend_on_input_order
    make = -> { (1..8).map { |i| doc("P#{i}", "/p#{i}/", tags: ["t"], date: BASE) } }
    one = make.call
    two = make.call.reverse
    run_generator(one, "count" => 5, "min_score" => 1)
    run_generator(two, "count" => 5, "min_score" => 1)
    urls = ->(posts) { posts.find { |p| p.url == "/p3/" }.data["related_posts"].map(&:url) }
    assert_equal urls.call(one), urls.call(two)
    assert_equal %w[/p1/ /p2/ /p4/ /p5/ /p6/], urls.call(one)
  end

  # --- 5. cross-collection and manual overrides ---

  def test_cross_collection_skips_collections_without_output
    a = doc("Alpha", "/a/", tags: ["t"])
    shown = doc("Shown", "/shown/", tags: ["t"])
    hidden = doc("Hidden", "/hidden/", tags: ["t"])
    cols = { "posts" => FakeCollection.new("posts", [a]),
             "shown" => FakeCollection.new("shown", [shown]),
             "hidden" => FakeCollection.new("hidden", [hidden], output: false) }
    run_generator([a], { "cross_collection" => true }, cols)
    assert_equal [shown], a.data["related_posts"]
  end

  def test_manual_override_tolerates_missing_trailing_slash
    target = doc("Target", "/2024/01/target/")
    a = doc("Alpha", "/a/", extra: { "related_posts" => ["/2024/01/target"] })
    run_generator([a, target])
    assert_equal [target], a.data["related_posts"]
  end

  def test_manual_override_resolves_against_candidate_pool
    other = doc("Other", "/notes/other/")
    a = doc("Alpha", "/a/", extra: { "related_posts" => ["/notes/other/"] })
    cols = { "notes" => FakeCollection.new("notes", [other]) }
    run_generator([a], { "cross_collection" => true }, cols)
    assert_equal [other], a.data["related_posts"]
  end

  def test_manual_override_warns_for_unresolved_entries
    target = doc("Target", "/target/")
    a = doc("Alpha", "/a/", extra: { "related_posts" => ["/target/", "/missing/"] })
    warnings = []
    Jekyll.logger.stub(:warn, ->(*args) { warnings << args.join(" ") }) do
      run_generator([a, target])
    end
    assert_equal [target], a.data["related_posts"]
    assert_equal 1, warnings.size
    assert_match(%r{/missing/}, warnings.first)
    assert_match(%r{/a/}, warnings.first)
  end

  # --- 6. Unicode keywords ---

  def test_keywords_are_unicode_aware
    g = Jekyll::BetterRelatedGenerator.new
    kw = g.send(:keywords, "Café Überraschung: Заголовок статьи, 東京タワー 2024")
    assert_includes kw, "café"
    assert_includes kw, "überraschung"
    assert_includes kw, "заголовок"
    assert_includes kw, "статьи"
    assert_includes kw, "東京タワー"
    assert_includes kw, "2024"
  end

  def test_non_ascii_titles_now_relate
    a = doc("Заголовок статьи", "/a/")
    b = doc("Другая статьи", "/b/")
    run_generator([a, b], "min_score" => 1)
    assert_equal [b], a.data["related_posts"]
  end

  def test_stop_words_still_excluded
    g = Jekyll::BetterRelatedGenerator.new
    assert_empty g.send(:keywords, "The and of for")
  end
end
