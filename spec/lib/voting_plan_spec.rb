require "rails_helper"

RSpec.describe VotingPlan do
  include ActiveSupport::Testing::TimeHelpers

  let(:today) { Date.new(2026, 5, 15) }

  before do
    legislature = create(:legislature, external_id: 57, starts_on: Date.new(2026, 2, 1), ends_on: Date.new(2030, 1, 31))
    LegislatureMembership.create!(deputy: create(:deputy), legislature: legislature)
  end

  it "starts at the oldest legislature any of our deputies sat in, never before the API has data" do
    expect(described_class.floor).to eq(Date.new(2026, 2, 1))

    old = create(:legislature, external_id: 40, starts_on: Date.new(1995, 2, 1), ends_on: Date.new(1999, 1, 31))
    LegislatureMembership.create!(deputy: Deputy.first, legislature: old)
    expect(described_class.floor).to eq(Date.new(1999, 2, 1))
  end

  it "is complete once every month from the floor to last month is" do
    expect(described_class.complete?(today: today)).to be(false)

    [ [ 2026, 2 ], [ 2026, 3 ], [ 2026, 4 ] ].each do |year, month|
      VotingMonth.for(year, month).update!(completed_at: Time.current)
    end

    expect(described_class.complete?(today: today)).to be(true)
  end

  it "plans the newest incomplete months, leaving out those in work or recently failed" do
    VotingMonth.for(2026, 4).update!(requested_at: 1.minute.ago)
    VotingMonth.for(2026, 3).update!(failed_at: 1.hour.ago)

    expect(described_class.next_months(5, today: today)).to eq([ [ 2026, 2 ] ])
  end

  it "does not ask the database for the floor again for every month it walks" do
    queries = 0
    counter = ->(*, payload) { queries += 1 if payload[:sql].include?("legislatures") }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      described_class.next_months(100, today: Date.new(2026, 12, 15))
    end

    expect(queries).to eq(1)
  end
end
