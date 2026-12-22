FactoryBot.define do
  factory :office_period do
    deputy
    started_on { Date.new(2023, 2, 1) }
    ended_on { nil }
  end

  factory :expense_month do
    deputy
    year { 2026 }
    month { 1 }
    total_cents { 100_00 }
    items_count { 2 }
    fetched_at { Time.current }
  end

  factory :proposition do
    sequence(:external_id) { |n| 900_000 + n }
    type_code { "PL" }
    sequence(:number) { |n| n }
    year { 2025 }
    presented_on { Date.new(2025, 3, 10) }
  end
end
