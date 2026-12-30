# Every 5 minutes: queues a fetch for each enabled source whose interval has passed (config/news_sources.yml).
class ScheduleNewsFetchJob < ApplicationJob
  queue_as :default

  SPACING = 5.seconds # several outlets share a company's servers; don't hit them all at once

  def perform
    due = NewsSource.enabled.map { |source| [ source, NewsFeed.for(source) ] }
                    .select { |source, feed| feed.due?(source.every) }
    due.each_with_index do |(source, feed), index|
      feed.update!(requested_at: Time.current)
      FetchNewsFeedJob.set(wait: index * SPACING).perform_later(source.key)
    end
  end
end
