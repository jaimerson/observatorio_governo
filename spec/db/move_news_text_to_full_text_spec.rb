require "rails_helper"
require Rails.root.join(Dir["db/data/*_move_news_text_to_full_text.rb"].first)

RSpec.describe MoveNewsTextToFullText do
  def article(slug, **attributes)
    NewsArticle.create!(source_key: "agencia-senado", url: "https://example.com/#{slug}", title: slug,
                        published_at: Time.current, **attributes)
  end

  it "moves the text of headline-only articles, leaves summaries alone, and can run twice" do
    text = article("texto", headline_only: true, description: "Texto integral")
    summary = article("resumo", headline_only: false, description: "Resumo")
    feed = NewsFeed.create!(source_key: "agencia-senado", etag: "abc", last_modified: "ontem")

    2.times { described_class.new.up }

    expect(text.reload).to have_attributes(description: nil, full_text: "Texto integral")
    expect(summary.reload).to have_attributes(description: "Resumo", full_text: nil)
    expect(feed.reload).to have_attributes(etag: nil, last_modified: nil)
  end
end
