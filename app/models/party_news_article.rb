# "This article is about this party", as decided by NewsClassification.
class PartyNewsArticle < ApplicationRecord
  belongs_to :party
  belongs_to :news_article
end
