# Stores a parsed feed. Idempotent: articles are upserted by canonical URL; the date and the source of the first
# sighting stay, a corrected headline replaces the old one.
module NewsArticleImporter
  MAX_AGE = 30.days # feeds can list very old items; we are not collecting an archive
  UPDATED = %i[title description headline_only full_text image_url image_credit].freeze

  module_function

  # The number of articles stored or updated.
  def feed(source, body, now: Time.current)
    rows = NewsFeedParser.parse(body).select { |item| source.covers?(item) }
                         .first(source.limit).filter_map { |item| row(source, item, now) }
    return 0 if rows.empty?

    NewsArticle.upsert_all(rows.uniq { |row| row[:url] }, unique_by: :url, update_only: UPDATED).length
  end

  def row(source, item, now)
    published_at = [ item.published_at || now, now ].min
    return if published_at < now - MAX_AGE

    summary = item.summary if source.summaries
    picture = source.image?(item.image_url)
    { source_key: source.key, url: item.url, title: item.title, description: summary, headline_only: summary.nil?,
      full_text: item.body || (item.description if summary.nil?), published_at: published_at,
      image_url: (item.image_url if picture), image_credit: (item.image_credit if picture) }
  end
end
