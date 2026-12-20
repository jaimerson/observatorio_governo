require "rails_helper"

RSpec.describe Proposition do
  describe ".needing_status" do
    it "has a version for the chain that ignores claims (status_stale)" do
      bill = create(:proposition, status_requested_at: 1.minute.ago)
      expect(described_class.needing_status).to be_empty
      expect(described_class.status_stale).to eq([ bill ])
    end

    it "wants bills never checked, newest first" do
      old = create(:proposition, presented_on: Date.new(2021, 1, 1))
      new = create(:proposition, presented_on: Date.new(2026, 1, 1))

      expect(described_class.needing_status).to eq([ new, old ])
    end

    it "ignores other kinds of proposition and bills being fetched right now" do
      create(:proposition, type_code: "REQ")
      create(:proposition, status_requested_at: 5.minutes.ago)
      stuck = create(:proposition, status_requested_at: 2.hours.ago)

      expect(described_class.needing_status).to eq([ stuck ])
    end

    it "rechecks recent bills monthly, but never laws or old bills" do
      stale = create(:proposition, presented_on: 1.year.ago, status_code: 915, status_fetched_at: 40.days.ago)
      create(:proposition, presented_on: 1.year.ago, status_code: 915, status_fetched_at: 5.days.ago)
      create(:proposition, presented_on: 1.year.ago, status_code: described_class::BECAME_LAW, status_fetched_at: 40.days.ago)
      create(:proposition, presented_on: 10.years.ago, status_code: 915, status_fetched_at: 40.days.ago)
      nil_status = create(:proposition, presented_on: 2.years.ago, status_code: nil, status_fetched_at: 40.days.ago)

      expect(described_class.needing_status).to contain_exactly(stale, nil_status)
    end
  end
end
