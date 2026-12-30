require "rails_helper"

RSpec.describe NewsArticleImporter do
  let(:source) { news_source }
  let(:now) { Time.zone.parse("2026-12-26 15:00") }

  it "is idempotent: the headline is corrected, the first date and source stay" do
    described_class.feed(source, news_fixture("rss.xml"), now: now)
    corrected = news_fixture("rss.xml").sub("apresenta projeto", "retira projeto")
    described_class.feed(news_source(key: "outro"), corrected, now: now + 1.hour)

    expect(NewsArticle.count).to eq(2)
    article = NewsArticle.find_by!(url: "https://example.com/politica/projeto?id=7")
    expect(article).to have_attributes(source_key: "exemplo", title: end_with("retira projeto"))
    expect(NewsArticle.find_by!(url: "https://example.com/politica/sem-data").published_at).to eq(now)
  end

  it "shows the summary, and keeps the text of an article without one out of sight" do
    described_class.feed(source, news_fixture("rss.xml"), now: now)
    with_summary = NewsArticle.find_by!(url: "https://example.com/politica/projeto?id=7")
    expect(with_summary).to have_attributes(headline_only: false, summary: with_summary.description)

    described_class.feed(news_source(summaries: false), news_fixture("rss.xml"), now: now)

    expect(with_summary.reload).to have_attributes(headline_only: true, summary: nil, description: be_present)
  end

  it "takes no more than the source's limit, nothing old, and never a date in the future" do
    expect(described_class.feed(news_source(limit: 1), news_fixture("rss.xml"), now: now)).to eq(1)
    expect(described_class.feed(source, news_fixture("atom.xml"), now: now + 60.days)).to eq(0)

    described_class.feed(source, news_fixture("atom.xml"), now: Time.zone.parse("2026-12-24"))
    expect(NewsArticle.find_by!(url: "https://example.com/noticia/1").published_at)
      .to eq(Time.zone.parse("2026-12-24"))
  end
end
