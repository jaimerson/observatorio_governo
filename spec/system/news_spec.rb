require "rails_helper"

RSpec.describe "News page", type: :system do
  it "adds older articles as the reader reaches the end of the list" do
    (NewsIndex::PER_PAGE * 2 + 1).times do |n|
      NewsArticle.create!(source_key: "agencia-camara", url: "https://example.com/#{n}", title: "Matéria #{n}",
                          published_at: n.minutes.ago)
    end

    visit news_path
    expect(page).to have_css("main h2", count: NewsIndex::PER_PAGE)

    [ 2, 3 ].each do |pages|
      page.execute_script("window.scrollTo(0, document.body.scrollHeight)")
      expect(page).to have_css("main h2", count: [ NewsIndex::PER_PAGE * pages, NewsIndex::PER_PAGE * 2 + 1 ].min)
    end

    expect(page).to have_no_link(I18n.t("news.index.more"))
  end
end
