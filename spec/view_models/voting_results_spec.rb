require "rails_helper"

RSpec.describe VotingResults do
  let(:voting) { create(:voting, voted_on: Date.new(2026, 3, 10), votes_total: 3) }
  let(:pt) { create(:party, identifier: "PT") }
  let(:pl) { create(:party, identifier: "PL") }

  def deputy_in_office(party, name)
    create(:deputy, party: party, name: name).tap do |deputy|
      OfficePeriod.create!(deputy: deputy, started_on: Date.new(2026, 1, 1))
    end
  end

  before do
    ana = deputy_in_office(pt, "Ana")
    bia = deputy_in_office(pt, "Bia")
    cau = deputy_in_office(pl, "Cau")
    deputy_in_office(pl, "Duda") # in office, did not vote
    left = create(:deputy, party: pl, name: "Eva") # not in office that day
    OfficePeriod.create!(deputy: left, started_on: Date.new(2020, 1, 1), ended_on: Date.new(2025, 1, 1))
    Vote.create!(voting: voting, deputy: ana, choice: "Sim", party_code: "PT")
    Vote.create!(voting: voting, deputy: bia, choice: "Não", party_code: "PT")
    Vote.create!(voting: voting, deputy: cau, choice: "Abstenção", party_code: "PSD") # changed party since
  end

  subject(:results) { described_class.new(voting) }

  it "counts yes, no, other and the absent (in office with no vote)" do
    expect(results.totals).to have_attributes(yes: 1, no: 1, other: 1, absent: 1, total: 4)
  end

  it "splits by the party the deputy had when voting, absentees by their current one" do
    expect(results.parties.transform_values { |totals| totals.to_h.values.first(4) }).to include(
      "PT" => [ 1, 1, 0, 0 ], "PSD" => [ 0, 0, 1, 0 ], "PL" => [ 0, 0, 0, 1 ]
    )
  end

  it "lists everyone by name" do
    expect(results.rows.map { |row| row.deputy.name }).to eq(%w[Ana Bia Cau Duda])
  end

  context "when the API lists votes of deputies we do not have" do
    let(:voting) { create(:voting, voted_on: Date.new(2026, 3, 10), votes_total: 300) }

    it "does not guess who was absent, and says the results are partial" do
      expect(results).not_to be_complete
      expect(results.totals).to have_attributes(yes: 1, no: 1, other: 1, absent: 0, total: 3)
      expect(results.rows.map(&:kind)).not_to include(:absent)
    end
  end

  it "builds the results of many votings with a fixed number of queries" do
    votings = Array.new(8) do |i|
      create(:voting, voted_on: Date.new(2026, 3, 10), votes_total: 0, external_id: "9#{i}-1")
    end
    queries = 0
    counter = ->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" || payload[:sql].match?(/\A(BEGIN|COMMIT|SAVEPOINT|RELEASE)/) }

    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
      described_class.batch(votings).each { |result| result.totals && result.parties }
    end

    expect(queries).to be <= 6
  end
end
