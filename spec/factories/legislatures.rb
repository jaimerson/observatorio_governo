FactoryBot.define do
  factory :legislature do
    sequence(:external_id) { |n| 100 + n }
    starts_on { Date.new(2023, 2, 1) }
    ends_on { Date.new(2027, 1, 31) }
  end
end
