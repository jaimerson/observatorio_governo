# Every 5 minutes: queues a fetch for each enabled source whose interval has passed (config/news_sources.yml), and
# the classification of articles that missed it.
class ScheduleNewsFetchJob < ApplicationJob
  queue_as :default

  SPACING = 5.seconds # several outlets share a company's servers; don't hit them all at once

  STRAGGLER_AGE = 30.minutes
  STRAGGLERS = 500

  def perform
    classify_stragglers
    due = NewsSource.enabled.map { |source| [ source, NewsFeed.for(source) ] }
                    .select { |source, feed| feed.due?(source.every) }
    due.each_with_index do |(source, feed), index|
      feed.update!(requested_at: Time.current)
      FetchNewsFeedJob.set(wait: index * SPACING).perform_later(source.key)
    end
  end

  private

  # Articles whose classification never ran: a lost job, or stored before the deputies were fetched.
  def classify_stragglers
    NewsArticle.where(classified_at: nil, updated_at: ...STRAGGLER_AGE.ago).limit(STRAGGLERS).ids
               .each { |id| ClassifyNewsArticleJob.perform_later(id) }
  end
end
