# A headline from an outlet's feed (config/news_sources.yml). Only the headline, outlet, date and link are ever
# shown; the description is what deputies and parties are matched against.
class NewsArticle < ApplicationRecord
  validates :source_key, :url, :title, :published_at, presence: true

  def source_name = NewsSource.find(source_key)&.name || source_key
end
