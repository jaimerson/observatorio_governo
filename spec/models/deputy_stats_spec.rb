require "rails_helper"

RSpec.describe DeputyStats do
  let(:today) { Date.new(2026, 12, 20) }
  let(:deputy) { create(:deputy) }
  let!(:legislature) { create(:legislature, external_id: 57, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31)) }
  let(:stats) { described_class.new(deputy, today: today) }

  before { create(:legislature, external_id: 56, starts_on: Date.new(2019, 2, 1), ends_on: Date.new(2023, 1, 31)) }

  it "has nothing until the sources are fetched" do
    expect([ stats.service, stats.spending, stats.bills ]).to eq([ nil, nil, nil ])
  end

  describe "#service" do
    it "adds up the periods, ending the open one today, and counts the legislatures" do
      create(:office_period, deputy: deputy, started_on: Date.new(2021, 2, 1), ended_on: Date.new(2022, 1, 31))
      create(:office_period, deputy: deputy, started_on: Date.new(2023, 2, 1), ended_on: nil)

      service = stats.service

      expect(service.days).to eq(365 + (today - Date.new(2023, 2, 1)).to_i + 1)
      expect(service).to have_attributes(since: Date.new(2021, 2, 1), terms: 2)
    end
  end

  describe "#spending" do
    before { create(:office_period, deputy: deputy, started_on: Date.new(2022, 11, 1)) }

    it "adds the months we have, separating this legislature, and says how many are missing" do
      create(:expense_month, deputy: deputy, year: 2022, month: 12, total_cents: 1_000) # previous legislature
      create(:expense_month, deputy: deputy, year: 2026, month: 12, total_cents: 5_000)
      create(:expense_month, deputy: deputy, year: 2026, month: 11, total_cents: 2_000, fetched_at: nil) # still loading

      spending = stats.spending

      expect(spending).to have_attributes(legislature_cents: 5_000, total_cents: 6_000, months_done: 1, months_expected: 47)
      expect(spending).not_to be_complete
    end

    it "is complete when every month in the legislature is in" do
      (Date.new(2023, 2, 1)..Date.new(2026, 12, 1)).select { |d| d.day == 1 }.each do |d|
        create(:expense_month, deputy: deputy, year: d.year, month: d.month, total_cents: 100)
      end

      expect(stats.spending).to be_complete
      expect(stats.spending.legislature_cents).to eq(47 * 100)
    end
  end

  describe "#bills" do
    before { deputy.update!(propositions_fetched_at: Time.current) }

    def authored(**attributes) = create(:proposition, **attributes).tap { |p| deputy.proposition_authorships.create!(proposition: p) }

    it "counts bills in this legislature and overall, and which statuses are unknown" do
      authored(presented_on: Date.new(2024, 5, 1), status_code: Proposition::BECAME_LAW, status_fetched_at: 1.day.ago)
      authored(presented_on: Date.new(2025, 5, 1), status_code: 915, status_fetched_at: 1.day.ago)
      authored(presented_on: Date.new(2026, 5, 1))
      authored(presented_on: Date.new(2020, 5, 1), status_code: Proposition::BECAME_LAW, status_fetched_at: 1.day.ago)
      authored(type_code: "REQ", presented_on: Date.new(2025, 1, 1))

      expect(stats.bills).to have_attributes(proposed: 3, proposed_total: 4, approved: 1, approved_total: 2, unchecked: 1, unchecked_total: 1)
      expect(stats.bills).not_to be_approved_complete
    end
  end
end
