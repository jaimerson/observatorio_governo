module NewsFixtures
  def news_fixture(name) = Rails.root.join("spec/fixtures/news/#{name}").binread

  def news_source(**attributes)
    NewsSource.build(key: "exemplo", name: "Exemplo", url: "https://example.com/feed", **attributes)
  end
end

RSpec.configure { |config| config.include NewsFixtures }
