require "rails_helper"

RSpec.describe PartyAttribution do
  let(:deputy) { create(:deputy) }

  before do
    PartyMembership.create!(deputy: deputy, party_identifier: "PHS", started_on: Date.new(2023, 2, 1),
                            ended_on: Date.new(2024, 3, 14))
    PartyMembership.create!(deputy: deputy, party_identifier: "PL", started_on: Date.new(2024, 3, 15),
                            ended_on: Date.new(2027, 1, 31))
  end

  def spend(year, month, *items)
    record = deputy.expense_months.create!(year: year, month: month, fetched_at: Time.current)
    items.each do |issued_on, cents, disallowed|
      record.expenses.create!(page: 1, issued_on: issued_on, document_cents: cents, disallowed_cents: disallowed || 0)
    end
  end

  def bill(id, presented_on, *authors)
    proposition = Proposition.create!(external_id: id, type_code: "PL", number: id, year: 2024, presented_on: presented_on)
    authors.each { |author| PropositionAuthorship.create!(deputy: author, proposition: proposition) }
  end

  it "counts spending by the party on each document's date, keeping apart what it can't attribute" do
    spend(2024, 3, [ Date.new(2024, 3, 14), 100 ], [ Date.new(2024, 3, 15), 200, 50 ], [ nil, 7 ])
    spend(2022, 5, [ Date.new(2022, 5, 1), 1_000 ])

    expect(described_class.spending_cents).to eq("PHS" => 107, "PL" => 150, nil => 1_000)
  end

  it "counts bills by the party when presented, each once per party" do
    colleague = create(:deputy)
    PartyMembership.create!(deputy: colleague, party_identifier: "PL", started_on: Date.new(2023, 2, 1),
                            ended_on: Date.new(2027, 1, 31))
    bill(1, Date.new(2023, 5, 1), deputy)
    bill(2, Date.new(2025, 5, 1), deputy, colleague)
    bill(3, Date.new(2020, 5, 1), deputy)

    expect(described_class.bills_count).to eq("PHS" => 1, "PL" => 1, nil => 1)
  end
end
