# The visible articles about a deputy or a party, newest first. Used by the deputy's news page and, later, by the
# party's.
module NewsMentionsQuery
  LINKS = { "Deputy" => [ DeputyNewsArticle, :deputy_id ], "Party" => [ PartyNewsArticle, :party_id ] }.freeze

  def self.call(subject)
    model, key = LINKS.fetch(subject.class.name)
    NewsArticle.where(hidden_at: nil)
               .where(id: model.where(key => subject.id, :hidden_at => nil).select(:news_article_id))
               .order(published_at: :desc, id: :desc)
  end
end
