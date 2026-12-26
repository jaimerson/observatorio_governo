# Stores what NewsClassification found for one article. Idempotent. A link somebody hid stays (and stays hidden);
# an article about nobody is deleted, keeping only a fingerprint of its URL so it isn't taken in again.
module NewsMentionImporter
  module_function

  def classify(article, classification)
    return unless classification.ready?

    result = classification.call(title: article.title, description: article.description)
    NewsArticle.transaction do
      replace(DeputyNewsArticle, :deputy_id, article, result.deputies)
      replace(PartyNewsArticle, :party_id, article, result.parties)
      if result.empty? && article.hidden_at.nil? && !linked?(article)
        skip(article)
      else
        article.update_columns(classified_at: Time.current)
      end
    end
  end

  def replace(model, key, article, links)
    model.where(news_article_id: article.id, hidden_at: nil).where.not(key => links.map(&:id)).delete_all
    return if links.empty?

    rows = links.map do |link|
      { key => link.id, news_article_id: article.id, score: link.score, matched_text: link.text,
        classifier_version: NewsClassification::VERSION }
    end
    model.upsert_all(rows, unique_by: [ key, :news_article_id ],
                           update_only: %i[score matched_text classifier_version])
  end

  def linked?(article)
    DeputyNewsArticle.exists?(news_article_id: article.id) || PartyNewsArticle.exists?(news_article_id: article.id)
  end

  def skip(article)
    NewsSkippedUrl.insert_all([ { url_digest: NewsSkippedUrl.digest(article.url) } ], unique_by: :url_digest)
    article.destroy!
  end
end
