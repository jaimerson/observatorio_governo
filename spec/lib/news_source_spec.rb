require "rails_helper"

RSpec.describe NewsSource do
  it "has a valid config/news_sources.yml with every outlet of the issue" do
    expect(described_class.all.map(&:key)).to contain_exactly(
      "agencia-camara", "agencia-brasil", "agencia-senado", "poder360", "congresso-em-foco", "cartacapital", "estadao",
      "folha", "veja", "intercept"
    )
  end

  it "covers only the listed sections or categories of a general feed" do
    item = lambda do |path, *categories|
      NewsFeedParser::Item.new("https://example.com/#{path}/x", "t", nil, nil, nil, nil, categories)
    end
    by_section = news_source(sections: %w[poder-governo])
    by_category = news_source(categories: %w[Poder])

    expect(by_section.covers?(item.("poder-governo"))).to be(true)
    expect(by_section.covers?(item.("poder-tech"))).to be(false)
    expect(by_category.covers?(item.("a", "Brasil", "Poder"))).to be(true)
    expect(by_category.covers?(item.("a", "Tecnologia"))).to be(false)
    expect(news_source.covers?(item.("poder-tech"))).to be(true)
  end

  it "refuses a feed that is not https" do
    expect { news_source(url: "http://example.com/feed") }.to raise_error(ArgumentError, /https/)
  end
end
