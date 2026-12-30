# A headline from an outlet's feed (config/news_sources.yml). description is the feed's short summary, nil when
# headline_only. full_text is the article's text, when the feed sends it: kept to work out later who it is about,
# and never shown to anyone.
class NewsArticle < ApplicationRecord
  validates :source_key, :url, :title, :published_at, presence: true

  # Guarded by the flag too: a row not yet moved to full_text still holds the text in description.
  def summary = (description unless headline_only?)

  def source_name = NewsSource.find(source_key)&.name || source_key
end
