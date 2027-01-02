require "rails_helper"

RSpec.describe FeedBuilder do
  let(:state) { create(:state) }
  let(:old_party) { create(:party, identifier: "OLD") }
  let(:new_party) { create(:party, external_id: 37_903, identifier: "PP") }
  let(:deputy) { create(:deputy, party: new_party, state: state) }

  def joined(party_external_id, from, to)
    PartyMembership.create!(deputy: deputy, party_identifier: "X", party_external_id: party_external_id,
                            started_on: from, ended_on: to)
  end

  def spend(day, cents = 100)
    month = deputy.expense_months.find_or_create_by!(year: day.year, month: day.month) { |m| m.fetched_at = Time.current }
    month.expenses.create!(page: 1, issued_on: day, document_cents: cents)
  end

  before do
    joined(old_party.external_id, Date.new(2023, 2, 1), 2.months.ago.to_date)
    joined(36_809, 2.months.ago.to_date + 1, Date.new(2030, 1, 1)) # a former id of the current party
  end

  it "attributes each event to the party at its date, under former ids too" do
    before_change = spend(3.months.ago.to_date)
    after_change = spend(1.month.ago.to_date)

    2.times { described_class.call }

    expect(FeedItem.pluck(:subject_id, :party_ids)).to contain_exactly(
      [ before_change.id, [ old_party.id ] ], [ after_change.id, [ new_party.id ] ]
    )
    expect(FeedItem.first).to have_attributes(deputy_ids: [ deputy.id ], state_ids: [ state.id ])
  end

  it "keeps an expense on its own date in Brasília" do
    expenses = Array.new(12) { spend(1.week.ago.to_date) }

    described_class.call

    expect(FeedItem.pluck(:occurred_at).map { |at| at.in_time_zone.to_date }).to all(eq(expenses.first.issued_on))
  end

  it "keeps a year, ignores the future, and drops what is gone" do
    spend(14.months.ago.to_date)
    spend(1.week.from_now.to_date)
    gone = spend(1.week.ago.to_date)
    described_class.call
    expect(FeedItem.count).to eq(1)

    gone.destroy!
    described_class.call(since: 1.hour.ago)

    expect(FeedItem.count).to eq(0)
  end

  it "has one item for a bill however many wrote it, and one per article, belonging to nobody" do
    other = create(:deputy, state: create(:state))
    bill = Proposition.create!(external_id: 1, type_code: "PL", number: 1, year: 2026, presented_on: 1.week.ago)
    [ deputy, other ].each { |author| PropositionAuthorship.create!(deputy: author, proposition: bill) }
    article = NewsArticle.create!(source_key: "agencia-camara", url: "https://example.org/a", title: "T",
                                  published_at: 1.day.ago)

    described_class.call

    expect(FeedItem.where(kind: "bill").sole.deputy_ids).to contain_exactly(deputy.id, other.id)
    expect(FeedItem.where(kind: "news").sole).to have_attributes(deputy_ids: [], party_ids: [], state_ids: [])

    article.destroy!
    described_class.call(since: 1.hour.ago)
    expect(FeedItem.where(kind: "news")).to be_empty
  end

  it "leaves out the news of an outlet that is no longer listed" do
    article = NewsArticle.create!(source_key: "agencia-camara", url: "https://example.org/a", title: "T",
                                  published_at: 1.day.ago)
    described_class.call

    article.update!(source_key: "gone")
    described_class.call

    expect(FeedItem.where(kind: "news")).to be_empty
  end

  it "includes votes" do
    voting = create(:voting, voted_on: 1.week.ago.to_date, registered_at: 1.week.ago, votes_fetched_at: Time.current)
    vote = Vote.create!(voting: voting, deputy: deputy, choice: "Sim", registered_at: 1.week.ago)

    described_class.call(since: 1.hour.ago)

    expect(FeedItem.sole).to have_attributes(kind: "vote", subject_id: vote.id, party_ids: [ new_party.id ])
  end
end
