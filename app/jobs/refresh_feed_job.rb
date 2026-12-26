# Brings the feed up to date (database only). Every 10 minutes it takes what changed lately, with room for a few
# missed runs; once a day it goes over the whole window, which also repairs anything an incremental run missed.
class RefreshFeedJob < ApplicationJob
  OVERLAP = 45.minutes

  queue_as :default

  # A positional argument: sidekiq-cron can't pass keywords.
  def perform(full = false) = FeedBuilder.call(since: (OVERLAP.ago unless full))
end
