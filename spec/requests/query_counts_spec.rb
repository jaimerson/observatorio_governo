require "rails_helper"

# The pages must not run more queries as the data grows (no N+1): the same page with three times the rows
# runs as many queries.
RSpec.describe "Query counts", type: :request do
  def count_queries
    count = 0
    counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" || payload[:sql].match?(/\A(BEGIN|COMMIT|SAVEPOINT|RELEASE)/) }
    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { yield }
    count
  end

  let(:party) { create(:party) }
  let(:deputies) { create_list(:deputy, 3, party: party) }
  let(:bill) { Proposition.create!(external_id: 1, type_code: "PL", number: 1, year: 2024, summary: "Altera.") }
  def next_id = @next_id = (@next_id || 100) + 1

  def add_voting(bill, day)
    voting = create(:voting, voted_on: day, registered_at: day.in_time_zone + 15.hours, votes_total: deputies.size)
    VotingProposition.create!(voting: voting, proposition: bill)
    deputies.each do |deputy|
      OfficePeriod.find_or_create_by!(deputy: deputy, started_on: Date.new(2020, 1, 1))
      Vote.create!(voting: voting, deputy: deputy, choice: "Sim", party_code: "PT")
    end
    voting
  end

  def add_bill_with_vote(deputy, day)
    other = Proposition.create!(external_id: next_id, type_code: "PL", number: next_id, year: 2024, summary: "x")
    voting = create(:voting, voted_on: day, registered_at: day.in_time_zone + 15.hours)
    VotingProposition.create!(voting: voting, proposition: other)
    Vote.create!(voting: voting, deputy: deputy, choice: "Não")
  end

  it "the bill page runs the same queries for 2 votings as for 8" do
    2.times { |i| add_voting(bill, Date.new(2026, 1, 1) + i) }
    get proposition_path(bill) # warm up (autoload, caches)
    few = count_queries { get proposition_path(bill) }

    6.times { |i| add_voting(bill, Date.new(2026, 2, 1) + i) }
    many = count_queries { get proposition_path(bill) }

    expect(many).to eq(few)
  end

  it "the deputy's votes card runs the same queries for 3 bills as for 12" do
    deputy = deputies.first
    3.times { |i| add_bill_with_vote(deputy, Date.new(2026, 1, 1) + i) }
    get deputy_path(deputy)
    few = count_queries { get deputy_path(deputy) }

    9.times { |i| add_bill_with_vote(deputy, Date.new(2026, 2, 1) + i) }
    many = count_queries { get deputy_path(deputy) }

    expect(many).to eq(few)
  end

  it "the bills index runs the same queries for 2 bills as for 15" do
    deputy = deputies.first
    2.times { |i| add_bill_with_vote(deputy, Date.new(2026, 1, 1) + i) }
    get propositions_path
    few = count_queries { get propositions_path }

    13.times { |i| add_bill_with_vote(deputy, Date.new(2026, 2, 1) + i) }
    many = count_queries { get propositions_path }

    expect(many).to eq(few)
  end

  it "the table of a voting runs the same queries for 3 deputies as for 9" do
    voting = add_voting(bill, Date.new(2026, 1, 1))
    get proposition_voting_path(bill, voting.external_id)
    few = count_queries { get proposition_voting_path(bill, voting.external_id) }

    more = create_list(:deputy, 6, party: party)
    more.each { |d| Vote.create!(voting: voting, deputy: d, choice: "Não", party_code: "PL") }
    voting.update!(votes_total: 9)
    many = count_queries { get proposition_voting_path(bill, voting.external_id) }

    expect(many).to eq(few)
  end
end
