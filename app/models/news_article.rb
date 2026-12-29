# A headline from an outlet's feed (config/news_sources.yml). description is the feed's short summary or, when
# headline_only, the article's text: kept to work out later who it is about, and never shown. Views use #summary.
class NewsArticle < ApplicationRecord
  validates :source_key, :url, :title, :published_at, presence: true

  def summary = (description unless headline_only?)

  def source_name = NewsSource.find(source_key)&.name || source_key
end
