FactoryBot.define do
  factory :deputy do
    sequence(:external_id) { |n| 200_000 + n }
    sequence(:name) { |n| "Deputado Teste #{n}" }
    kind { "federal" }
    situation { "Exercício" }
    listed_at { Time.current }
    photo_url { "https://www.camara.leg.br/internet/deputado/bandep/#{external_id}.jpg" }
    uri { "https://dadosabertos.camara.leg.br/api/v2/deputados/#{external_id}" }

    trait :former do
      situation { "Fim de Mandato" }
      listed_at { nil }
    end

    trait :with_details do
      civil_name { "DEPUTADO CIVIL" }
      sex { "F" }
      birth_date { Date.new(1980, 5, 17) }
      birth_city { "Recife" }
      education { "Superior" }
      social_urls { [ "https://www.instagram.com/teste" ] }
      office_building { "4" }
      office_room { "639" }
      office_floor { "6" }
      office_phone { "3215-5639" }
      office_email { "dep.teste@camara.leg.br" }
      details_fetched_at { Time.current }
    end
  end
end
