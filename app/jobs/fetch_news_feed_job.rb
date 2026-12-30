# Fetches one news source's feed (one HTTP call). The cron run comes back soon anyway, so a failure is retried only a
# couple of times; the per-host circuit breaker alerts when an outlet stays down.
class FetchNewsFeedJob < ApplicationJob
  queue_as :default

  MAX_WAIT = 5.minutes # longer than this, the next scheduled run will do

  retry_on News::Error, wait: :polynomially_longer, attempts: 3 do |job, error|
    key = job.arguments.first
    IssueReporter.warn("News feed #{key} failed: #{error.message}", fingerprint: [ "news-feed-failed", key ])
  end

  rescue_from(News::Throttled) do |e|
    retry_job(wait: e.retry_after + rand) if e.retry_after <= MAX_WAIT
  end

  def perform(source_key)
    source = NewsSource.find(source_key)
    NewsFeedFetch.call(source) if source&.enabled
  end
end
