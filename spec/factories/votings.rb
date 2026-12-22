FactoryBot.define do
  factory :voting do
    sequence(:external_id) { |n| "#{1000 + n}-#{n}" }
    voted_on { Date.new(2026, 3, 10) }
    registered_at { Time.zone.local(2026, 3, 10, 15) }
    body_code { "PLEN" }
    description { "Aprovado o requerimento." }
  end
end
