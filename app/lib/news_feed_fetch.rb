# One conditional fetch of one source, stored. Shared by the job and the rake task.
module NewsFeedFetch
  module_function

  def call(source, client: News::Client.new)
    feed = NewsFeed.for(source)
    response = client.get(source.url, etag: feed.etag, last_modified: feed.last_modified)
    stored = response.not_modified? ? 0 : NewsArticleImporter.feed(source, response.body)
    # The validators are saved only after the items are, so a failed import is fetched again.
    feed.update!(etag: response.etag, last_modified: response.last_modified, fetched_at: Time.current)
    NewsArticle.where(source_key: source.key, classified_at: nil).ids
               .each { |id| ClassifyNewsArticleJob.perform_later(id) }
    stored
  end
end
