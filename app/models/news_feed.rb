# Where a news source stands (see CreateNewsFeeds): one row per key of config/news_sources.yml.
class NewsFeed < ApplicationRecord
  validates :source_key, presence: true

  def self.for(source) = create_or_find_by!(source_key: source.key)

  # Is it time to ask the outlet again? A queued fetch counts, so a slow queue doesn't pile them up.
  def due?(every, now: Time.current)
    last = [ requested_at, fetched_at ].compact.max
    last.nil? || last <= now - every.minutes + 1.minute # the scheduler's own clock jitter
  end
end
