FactoryBot.define do
  factory :state do
    sequence(:external_id) { |n| 100 + n }
    sequence(:abbreviation) { |n| "S#{n}" }
    name { "Estado de Teste" }
  end
end
