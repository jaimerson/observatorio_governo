# Where each news source of config/news_sources.yml stands: when it was last fetched and the validators the outlet
# gave us, so the next request can be conditional (If-None-Match / If-Modified-Since). See docs/news.md.
class CreateNewsFeeds < ActiveRecord::Migration[8.1]
  def change
    create_table :news_feeds do |t|
      t.string :source_key, null: false
      t.string :etag
      t.string :last_modified # the header as sent, to be echoed back
      t.datetime :requested_at # a fetch was queued
      t.datetime :fetched_at # the last successful fetch (including "not modified")
      t.timestamps
    end

    add_index :news_feeds, :source_key, unique: true
  end
end
