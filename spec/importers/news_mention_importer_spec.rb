require "rails_helper"

RSpec.describe NewsMentionImporter do
  let(:deputy) { create(:deputy, name: "Maria Quitéria Sampaio") }
  let(:article) { create(:news_article, title: "Deputada #{deputy.name} apresenta projeto", classified_at: nil) }

  def classify(record = article) = ClassifyNewsArticleJob.perform_now(record.id)

  it "stores who the article is about, with score, version and the matched words, idempotently" do
    classify
    article.reload.update!(classified_at: nil)
    classify

    expect(DeputyNewsArticle.sole).to have_attributes(
      deputy_id: deputy.id, score: 0.95, matched_text: deputy.name, classifier_version: NewsClassification::VERSION
    )
    expect(article.reload.classified_at).to be_present
  end

  it "keeps only a fingerprint of an article about nobody, and does not take it in again" do
    deputy
    nobody = create(:news_article, title: "Chove na capital", classified_at: nil,
                                   url: "https://example.com/politica/sem-data")

    classify(nobody)
    expect(NewsArticle.exists?(nobody.id)).to be(false)
    expect(NewsSkippedUrl.sole.url_digest).to eq(NewsSkippedUrl.digest(nobody.url))

    NewsArticleImporter.feed(news_source, news_fixture("rss.xml"), now: Time.zone.parse("2026-12-26 15:00"))
    expect(NewsArticle.pluck(:url)).not_to include(nobody.url)
  end

  it "keeps everything until there are deputies to match" do
    article = create(:news_article, title: "Chove na capital", classified_at: nil)

    classify(article)

    expect(article.reload.classified_at).to be_nil
  end

  it "drops a link the corrected text no longer supports, but never one that was hidden" do
    other = create(:deputy, name: "Josefa Albuquerque Prado")
    article.update!(title: "Deputadas #{deputy.name} e deputada #{other.name}")
    classify
    DeputyNewsArticle.find_by!(deputy: other).update!(hidden_at: Time.current)

    article.reload.update!(title: "Chove na capital", classified_at: nil)
    classify

    expect(DeputyNewsArticle.pluck(:deputy_id)).to eq([ other.id ])
    expect(article.reload.classified_at).to be_present
  end

  it "classifies again an article whose headline changed, and only then" do
    now = Time.zone.parse("2026-12-26 15:00")
    NewsArticleImporter.feed(news_source, news_fixture("rss.xml"), now: now)
    NewsArticle.update_all(classified_at: now)

    NewsArticleImporter.feed(news_source, news_fixture("rss.xml"), now: now)
    expect(NewsArticle.where(classified_at: nil)).to be_empty

    NewsArticleImporter.feed(news_source, news_fixture("rss.xml").sub("apresenta", "retira"), now: now)
    expect(NewsArticle.where(classified_at: nil).count).to eq(1)
  end
end
