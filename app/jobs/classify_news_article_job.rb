# Decides who one stored article is about. Reads only our database.
class ClassifyNewsArticleJob < ApplicationJob
  queue_as :default

  def perform(article_id)
    article = NewsArticle.find_by(id: article_id)
    NewsMentionImporter.classify(article, NewsClassification.new) if article && article.classified_at.nil?
  end
end
