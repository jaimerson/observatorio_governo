# Stores a parsed feed. Idempotent: articles are upserted by canonical URL; the date and the source of the first
# sighting stay, a corrected headline replaces the old one (and the article is classified again). Articles already
# found to be about nobody are left out.
module NewsArticleImporter
  MAX_AGE = 30.days # feeds can list very old items; we are not collecting an archive

  # A headline or summary that changed has to be classified again.
  UPDATE = <<~SQL.squish.freeze
    title = excluded.title, description = excluded.description,
    classified_at = CASE WHEN news_articles.title = excluded.title
                          AND news_articles.description IS NOT DISTINCT FROM excluded.description
                         THEN news_articles.classified_at END,
    updated_at = CURRENT_TIMESTAMP
  SQL

  module_function

  # The number of articles stored or updated.
  def feed(source, body, now: Time.current)
    rows = NewsFeedParser.parse(body).first(source.limit).filter_map { |item| row(source, item, now) }
    rows = without_skipped(rows.uniq { |row| row[:url] })
    return 0 if rows.empty?

    NewsArticle.upsert_all(rows, unique_by: :url, on_duplicate: Arel.sql(UPDATE)).length
  end

  def without_skipped(rows)
    digests = rows.index_by { |row| NewsSkippedUrl.digest(row[:url]) }
    digests.except(*NewsSkippedUrl.where(url_digest: digests.keys).pluck(:url_digest)).values
  end

  def row(source, item, now)
    published_at = [ item.published_at || now, now ].min
    return if published_at < now - MAX_AGE

    { source_key: source.key, url: item.url, title: item.title, description: item.description,
      published_at: published_at }
  end
end
