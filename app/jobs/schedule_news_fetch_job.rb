# Every 5 minutes: queues a fetch for each enabled source whose interval has passed (config/news_sources.yml).
class ScheduleNewsFetchJob < ApplicationJob
  queue_as :default

  SPACING = 5.seconds # several outlets share a company's servers; don't hit them all at once

  def perform
    sources = NewsSource.enabled
    feeds = NewsFeed.for_all(sources)
    due = sources.select { |source| feeds.fetch(source.key).due?(source.every) }
    return if due.empty?

    # Claimed all at once, before queueing.
    NewsFeed.where(source_key: due.map(&:key)).update_all(requested_at: Time.current, updated_at: Time.current)
    due.each_with_index do |source, index|
      FetchNewsFeedJob.set(wait: index * SPACING).perform_later(source.key)
    end
  end
end
