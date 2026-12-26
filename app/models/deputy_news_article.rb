# "This article is about this deputy", as decided by NewsClassification.
class DeputyNewsArticle < ApplicationRecord
  belongs_to :deputy
  belongs_to :news_article
end
