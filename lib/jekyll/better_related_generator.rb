# frozen_string_literal: true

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

    # Common English stop words to exclude from keyword matching
    STOP_WORDS = %w[
      a an the and or but in on at to for of with is are was were be been
      this that it its by from as into about up out if so do does did
      how what when where who which will would could should have has had
      not no can more some than then their they them there these those
      all any each just like may my our own said such use your
    ].to_set.freeze

    def generate(site)
      @site   = site
      @config = site.config["better_related"] || {}

      count      = (@config["count"] || 3).to_i
      min_score  = (@config["min_score"] || 1).to_f

      candidates = collect_candidates

      site.posts.docs.each do |post|
        # Per-post manual override: list of URLs
        override = post.data["related_posts"]
        if override.is_a?(Array)
          post.data["related_posts"] = resolve_manual(override)
          next
        end

        # Per-post opt-out
        next if override == false

        scored = candidates
          .reject { |c| c.equal?(post) }
          .map    { |c| [c, score(post, c)] }
          .select { |_, s| s >= min_score }
          .sort_by { |_, s| -s }
          .first(count)
          .map(&:first)

        post.data["related_posts"] = scored
      end
    end

    private

    def collect_candidates
      docs = @site.posts.docs.dup
      if @config["cross_collection"]
        @site.collections.each_value do |col|
          next if col.label == "posts"
          docs += col.docs
        end
      end
      docs
    end

    def score(post, candidate)
      s = 0.0

      # Tag overlap
      post_tags = Array(post.data["tags"]).map(&:downcase)
      cand_tags = Array(candidate.data["tags"]).map(&:downcase)
      s += (post_tags & cand_tags).size * TAG_WEIGHT

      # Category match
      post_cats = Array(post.data["categories"]).map(&:downcase)
      cand_cats = Array(candidate.data["categories"]).map(&:downcase)
      s += (post_cats & cand_cats).size * CATEGORY_WEIGHT

      # Category singular field
      if post.data["category"] && candidate.data["category"]
        s += CATEGORY_WEIGHT if post.data["category"].downcase == candidate.data["category"].downcase
      end

      # Title keyword overlap
      post_kw = keywords(post.data["title"].to_s)
      cand_kw = keywords(candidate.data["title"].to_s)
      s += (post_kw & cand_kw).size * KEYWORD_WEIGHT

      # Recency penalty
      post_date = post.data["date"]
      cand_date = candidate.data["date"]
      if post_date && cand_date
        months_apart = (post_date.to_time - cand_date.to_time).abs / SECONDS_PER_MONTH
        s -= months_apart * RECENCY_PENALTY
      end

      s
    end

    def keywords(title)
      title.downcase
           .gsub(/[^a-z0-9\s]/, " ")
           .split
           .reject { |w| STOP_WORDS.include?(w) || w.length < 3 }
           .to_set
    end

    def resolve_manual(urls)
      urls.filter_map do |url|
        @site.posts.docs.find { |p| p.url == url }
      end
    end
  end
end
