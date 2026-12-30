# Where a news source stands (see CreateNewsFeeds): one row per key of config/news_sources.yml.
class NewsFeed < ApplicationRecord
  validates :source_key, presence: true

  # Looks before inserting: the row nearly always exists, and a refused INSERT is not free.
  def self.for(source) = find_or_create_by!(source_key: source.key)

  # The rows of many sources by key, creating the missing ones, in at most three queries.
  def self.for_all(sources)
    keys = sources.map(&:key)
    feeds = where(source_key: keys).index_by(&:source_key)
    missing = keys - feeds.keys
    return feeds if missing.empty?

    insert_all(missing.map { |key| { source_key: key } }, unique_by: :source_key)
    feeds.merge(where(source_key: missing).index_by(&:source_key))
  end

  # Is it time to ask the outlet again? A queued fetch counts, so a slow queue doesn't pile them up.
  def due?(every, now: Time.current)
    last = [ requested_at, fetched_at ].compact.max
    last.nil? || last <= now - every.minutes + 1.minute # the scheduler's own clock jitter
  end
end
