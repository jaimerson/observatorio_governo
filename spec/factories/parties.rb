FactoryBot.define do
  factory :party do
    sequence(:external_id) { |n| 36_000 + n }
    sequence(:identifier) { |n| "PT#{n}" }
    name { "Partido de Teste" }
    seated { true }
    uri { "https://dadosabertos.camara.leg.br/api/v2/partidos/#{external_id}" }
  end
end
