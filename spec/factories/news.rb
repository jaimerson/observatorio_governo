FactoryBot.define do
  factory :news_article do
    source_key { "g1" }
    sequence(:url) { |n| "https://example.com/noticia/#{n}" }
    sequence(:title) { |n| "Notícia de teste #{n}" }
    published_at { Time.current }
    classified_at { Time.current }
  end
end
