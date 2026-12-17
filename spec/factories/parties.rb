FactoryBot.define do
  factory :party do
    sequence(:camara_id) { |n| 36_000 + n }
    sequence(:acronym) { |n| "PT#{n}" }
    name { "Partido de Teste" }
    uri { "https://dadosabertos.camara.leg.br/api/v2/partidos/#{camara_id}" }
  end
end
