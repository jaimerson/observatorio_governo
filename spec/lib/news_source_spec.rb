require "rails_helper"

RSpec.describe NewsSource do
  it "has a valid config/news_sources.yml with every outlet of the issue" do
    expect(described_class.all.map(&:key)).to contain_exactly(
      "agencia-camara", "agencia-senado", "poder360", "congresso-em-foco", "jota", "cartacapital",
      "correio-braziliense", "estadao", "o-globo", "valor", "g1", "gazeta-do-povo"
    )
  end

  it "refuses a feed that is not https" do
    expect { news_source(url: "http://example.com/feed") }.to raise_error(ArgumentError, /https/)
  end
end
