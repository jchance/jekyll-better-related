# frozen_string_literal: true

require "set"
require "jekyll"

module Jekyll
  class BetterRelatedGenerator < Generator
    safe true
    priority :low

    # Scoring weights
    TAG_WEIGHT      = 3
    CATEGORY_WEIGHT = 2
    KEYWORD_WEIGHT  = 1
    # Recency: subtract this many points per 30-day interval of separation
    RECENCY_PENALTY = 0.1
    SECONDS_PER_MONTH = 60 * 60 * 24 * 30

    # Upper bound on the recency penalty, in points, used when the site does
    # not set `max_recency_penalty`. With 1.0 a single shared tag (3 points)
    # always stays above the default `min_score` of 1, however old the posts
    # are. Set this to nil to make "no cap" the default again (the 0.1.0
    # behaviour); sites can also opt out with `max_recency_penalty: false`.
    DEFAULT_MAX_RECENCY_PENALTY = 1.0

    # Common English stop words to exclude from keyword matching
    STOP_WORDS = %w[
      a an the and or but in on at to for of with is are was were be been
      this that it its by from as into about up out if so do does did
      how what when where who which will would could should have has had
      not no can more some than then their they them there these those
      all any each just like may my our own said such use your
    ].to_set.freeze

    # Everything the scorer needs to know about one document, computed once.
    Profile = Struct.new(:doc, :tags, :categories, :category, :keywords, :time, :url)

    EMPTY = [].freeze

    def generate(site)
      @site   = site
      @config = site.config["better_related"] || {}
      @recency_cap = nil

      count      = (@config["count"] || 3).to_i
      min_score  = (@config["min_score"] || 1).to_f

      build_pool
      build_index

      site.posts.docs.each_with_index do |post, i|
        # Per-post manual override: list of URLs
        override = post.data["related_posts"]
        if override.is_a?(Array)
          post.data["related_posts"] = resolve_manual(post, override)
          next
        end

        # Per-post opt-out
        next if override == false

        post.data["related_posts"] = top_related(i, count, min_score)
      end
    end

    private

    # --- candidate pool -------------------------------------------------

    def collect_candidates
      docs = @site.posts.docs.dup
      if @config["cross_collection"]
        @site.collections.each_value do |col|
          next if col.label == "posts"
          next unless outputs?(col)
          docs += col.docs
        end
      end
      docs
    end

    # Collections with `output: false` have no pages, so linking to their
    # documents would produce dead links.
    def outputs?(collection)
      if collection.respond_to?(:write?)
        collection.write?
      elsif collection.respond_to?(:metadata)
        collection.metadata["output"] ? true : false
      else
        true
      end
    end

    def build_pool
      @pool = collect_candidates
      @profiles = @pool.map { |doc| profile_for(doc) }
      @by_url = {}
      @profiles.each { |pr| @by_url[normalize_url(pr.url)] ||= pr.doc }
    end

    # Inverted indexes: term => positions in the pool. Only documents that
    # share at least one term with a post are ever scored.
    def build_index
      @tag_index = Hash.new { |h, k| h[k] = [] }
      @cat_index = Hash.new { |h, k| h[k] = [] }
      @category_index = Hash.new { |h, k| h[k] = [] }
      @kw_index = Hash.new { |h, k| h[k] = [] }

      @profiles.each_with_index do |pr, i|
        pr.tags.each       { |t| @tag_index[t] << i }
        pr.categories.each { |t| @cat_index[t] << i }
        @category_index[pr.category] << i if pr.category
        pr.keywords.each   { |t| @kw_index[t] << i }
      end
      [@tag_index, @cat_index, @category_index, @kw_index].each { |h| h.default_proc = nil }
    end

    # --- profiles ---------------------------------------------------------

    def profile_for(doc)
      data = doc.data
      Profile.new(
        doc,
        normalize_list(data["tags"]),
        normalize_list(data["categories"]),
        normalize_scalar(data["category"]),
        keywords(data["title"].to_s),
        time_of(data["date"]),
        doc.url
      )
    end

    # Coerce front matter values to a set of lowercase strings. Numbers and
    # booleans (`tags: [2024]`, `tags: [yes]`) become strings; nil and blank
    # entries are ignored.
    def normalize_list(value)
      Array(value).flatten.each_with_object(Set.new) do |v, set|
        s = normalize_scalar(v)
        set << s if s
      end
    end

    def normalize_scalar(value)
      value = value.first if value.is_a?(Array)
      return nil if value.nil?

      s = value.to_s.strip.downcase
      s.empty? ? nil : s
    end

    # Seconds since the epoch as an exact number (Integer when whole), so
    # pairwise differences are cheap and give the same result as Time#-.
    def time_of(date)
      return nil unless date.respond_to?(:to_time)

      r = date.to_time.to_r
      r.denominator == 1 ? r.numerator : r
    end

    # --- scoring ----------------------------------------------------------

    def top_related(index, count, min_score)
      me = @profiles[index]
      base = shared_term_scores(me)

      # A candidate sharing nothing scores zero minus its recency penalty, so
      # it can only qualify when min_score is not positive. Then scan all.
      positions = min_score <= 0 ? (0...@profiles.size) : base.keys

      top = [] # best first, at most `count` entries of [profile, score]
      positions.each do |i|
        next if i == index

        shared = base.fetch(i, 0)
        next if shared < min_score # the penalty can only lower the score

        cand = @profiles[i]
        s = shared.to_f - recency_penalty(me, cand)
        next if s < min_score

        insert_ranked(top, cand, s, count)
      end

      top.map { |cand, _| cand.doc }
    end

    # Keep `top` sorted by score desc, then date desc, then URL, trimmed to
    # `count` entries, without sorting every candidate.
    def insert_ranked(top, cand, score, count)
      return if count <= 0
      return if top.size >= count && !ranks_before?(cand, score, *top.last)

      pos = top.index { |other, other_score| ranks_before?(cand, score, other, other_score) } || top.size
      top.insert(pos, [cand, score])
      top.pop if top.size > count
    end

    def ranks_before?(cand, score, other, other_score)
      return score > other_score if score != other_score

      a = date_sort_key(cand)
      b = date_sort_key(other)
      return a < b if a != b

      cand.url.to_s < other.url.to_s
    end

    # position => points from shared tags, categories and title keywords
    def shared_term_scores(me)
      scores = Hash.new(0)
      me.tags.each       { |t| (@tag_index[t] || EMPTY).each { |i| scores[i] += TAG_WEIGHT } }
      me.categories.each { |t| (@cat_index[t] || EMPTY).each { |i| scores[i] += CATEGORY_WEIGHT } }
      if me.category
        (@category_index[me.category] || EMPTY).each { |i| scores[i] += CATEGORY_WEIGHT }
      end
      me.keywords.each { |t| (@kw_index[t] || EMPTY).each { |i| scores[i] += KEYWORD_WEIGHT } }
      scores
    end

    def recency_penalty(a, b)
      return 0.0 unless a.time && b.time

      months_apart = (a.time - b.time).abs.to_f / SECONDS_PER_MONTH
      penalty = months_apart * RECENCY_PENALTY
      cap = recency_cap
      penalty > cap ? cap : penalty
    end

    def recency_cap
      @recency_cap ||= begin
        cfg = (@config || {})["max_recency_penalty"]
        cfg = DEFAULT_MAX_RECENCY_PENALTY if cfg.nil?
        if cfg == false || cfg.nil?
          Float::INFINITY
        else
          [cfg.to_f, 0.0].max
        end
      end
    end

    # Newer first; documents without a date sort last.
    def date_sort_key(profile)
      profile.time ? -profile.time : Float::INFINITY
    end

    # Score of one pair, computed straight from the two profiles. The
    # generator uses the inverted index instead; this is the same arithmetic
    # and is kept for direct testing.
    def score(post, candidate)
      a = profile_for(post)
      b = profile_for(candidate)

      s = (a.tags & b.tags).size * TAG_WEIGHT
      s += (a.categories & b.categories).size * CATEGORY_WEIGHT
      s += CATEGORY_WEIGHT if a.category && a.category == b.category
      s += (a.keywords & b.keywords).size * KEYWORD_WEIGHT

      s.to_f - recency_penalty(a, b)
    end

    def keywords(title)
      title.downcase
           .gsub(/[^\p{L}\p{M}\p{N}\s]/, " ")
           .split
           .reject { |w| STOP_WORDS.include?(w) || w.length < 3 }
           .to_set
    end

    # --- manual overrides ---------------------------------------------------

    def normalize_url(url)
      url.to_s.strip.sub(%r{/+\z}, "")
    end

    def resolve_manual(post, urls)
      urls.filter_map do |url|
        found = @by_url[normalize_url(url)]
        unless found
          Jekyll.logger.warn(
            "BetterRelated:",
            "#{post.url}: related_posts entry #{url.inspect} does not match any " \
            "published document, skipping it"
          )
        end
        found
      end
    end
  end
end
