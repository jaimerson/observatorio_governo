require "rails_helper"

# The page's one query. The statistics (the first half) are the rules the page has always followed; the second half is
# the rest of what the query returns.
RSpec.describe DeputyPageQuery do
  let(:today) { Date.new(2026, 12, 20) }
  let(:deputy) { create(:deputy) }
  let!(:legislature) { create(:legislature, external_id: 57, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31)) }
  let(:page) { described_class.call(deputy.id, today: today) }
  let(:stats) { page.stats }

  let!(:previous) { create(:legislature, external_id: 56, starts_on: Date.new(2019, 2, 1), ends_on: Date.new(2023, 1, 31)) }

  def members_fetched = Legislature.update_all(members_fetched_at: Time.current)

  it "has nothing until the sources are fetched" do
    expect([ stats.service, stats.spending, stats.bills ]).to eq([ nil, nil, nil ])
  end

  describe "#service" do
    it "adds up the periods, ending the open one today, and counts the legislatures" do
      create(:office_period, deputy: deputy, started_on: Date.new(2021, 2, 1), ended_on: Date.new(2022, 1, 31))
      create(:office_period, deputy: deputy, started_on: Date.new(2023, 2, 1), ended_on: nil)

      members_fetched
      service = stats.service

      expect(service.days).to eq(365 + (today - Date.new(2023, 2, 1)).to_i + 1)
      expect(service).to have_attributes(since: Date.new(2019, 2, 1), terms: 2, days_complete: true) # since = start of his first legislature
    end

    it "waits until every legislature's members are known: the years would be wrong otherwise" do
      create(:office_period, deputy: deputy, started_on: Date.new(2023, 2, 1))
      legislature.update!(members_fetched_at: Time.current) # `previous` is still missing

      expect(stats.service).to be_nil
    end

    it "counts the mandates the deputy's own history leaves out, and says the time is then a lower bound" do
      create(:office_period, deputy: deputy, started_on: Date.new(2023, 2, 1), ended_on: nil)
      older = create(:legislature, external_id: 50, starts_on: Date.new(1995, 2, 1), ends_on: Date.new(1999, 1, 31))
      [ older, previous, legislature ].each { |l| deputy.legislature_memberships.create!(legislature: l) }
      members_fetched

      expect(stats.service).to have_attributes(terms: 3, since: Date.new(1995, 2, 1), days_complete: false)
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

  describe "#bills, approved" do
    before { deputy.update!(propositions_fetched_at: Time.current) }

    it "counts bills that became law and bills awaiting the Senate, and keeps the two apart" do
      [ Proposition::BECAME_LAW, Proposition::BECAME_LAW, Proposition::AWAITING_SENATE, 915 ].each do |code|
        bill = create(:proposition, presented_on: Date.new(2025, 1, 1), status_code: code, status_fetched_at: 1.day.ago)
        deputy.proposition_authorships.create!(proposition: bill)
      end

      expect(stats.bills).to have_attributes(approved: 3, became_law: 2, awaiting_senate: 1)
    end
  end

  describe "the legislature in session" do
    it "is the one in session today, or the newest during the recess" do
      expect(stats.legislature.external_id).to eq(57)
      expect(described_class.call(deputy.id, today: Date.new(2027, 2, 1)).stats.legislature.external_id).to eq(57)
      expect(described_class.call(deputy.id, today: Date.new(2022, 6, 1)).stats.legislature.external_id).to eq(56)
    end
  end

  describe "#spending, the months in office" do
    it "are the months ExpensePlan plans for, which is what the fetch jobs fetch" do
      create(:office_period, deputy: deputy, started_on: Date.new(2022, 3, 15), ended_on: Date.new(2022, 9, 2))
      create(:office_period, deputy: deputy, started_on: Date.new(2023, 2, 1))
      older = create(:legislature, external_id: 50, starts_on: Date.new(2007, 2, 1), ends_on: Date.new(2011, 1, 31))
      [ older, previous ].each { |l| deputy.legislature_memberships.create!(legislature: l) }

      expected = ExpensePlan.months_for(deputy, today: today)
      here = expected.select { |year, month| Date.new(year, month, 1) <= legislature.ends_on && Date.new(year, month, -1) >= legislature.starts_on }

      expect(stats.spending).to have_attributes(all_expected: expected.size, months_expected: here.size)
    end
  end

  describe "the deputy" do
    it "comes with the party, state and legislatures it links to, and never the CPF" do
      party = create(:party, leader: nil)
      deputy.update!(party: party, state: create(:state), birth_state: create(:state, abbreviation: "PE"), legislature: legislature)
      party.update!(leader: deputy)

      loaded = page.deputy
      queries = 0
      counter = ->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") do
        expect([ loaded.party, loaded.state, loaded.birth_state, loaded.legislature, loaded.led_party ].map(&:id))
          .to eq([ party.id, deputy.state_id, deputy.birth_state_id, legislature.id, party.id ])
      end

      expect(queries).to eq(0)
      expect(loaded).to have_attributes(name: deputy.name, details_fetched_at: deputy.details_fetched_at)
      expect { loaded.cpf }.to raise_error(ActiveModel::MissingAttributeError)
    end

    it "leaves the associations empty for a deputy without them, with no queries" do
      loaded = page.deputy

      expect([ loaded.party, loaded.state, loaded.legislature, loaded.led_party ]).to all(be_nil)
    end

    it "is found by the id of its page address, and a missing one is not found" do
      expect(described_class.call(deputy.to_param).deputy.id).to eq(deputy.id)
      expect { described_class.call("0-nobody") }.to raise_error(ActiveRecord::RecordNotFound)
      expect { described_class.call("abc") }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  describe "the votes" do
    def vote(day, choice, *bills)
      voting = create(:voting, voted_on: day, registered_at: day.in_time_zone + 15.hours)
      bills.each { |bill| VotingProposition.create!(voting: voting, proposition: bill) }
      Vote.create!(voting: voting, deputy: deputy, choice: choice)
    end

    def bill(number) = Proposition.create!(external_id: 500 + number, type_code: "PL", number: number, year: 2024, summary: "Bill #{number}")

    it "lists the deputy's latest vote on each bill, newest first, with the bill" do
      first, second = bill(1), bill(2)
      vote(Date.new(2026, 1, 1), "Não", first)
      vote(Date.new(2026, 2, 1), "Sim", second)
      vote(Date.new(2026, 3, 1), "Sim", first) # the second vote on the first bill replaces the first
      vote(Date.new(2026, 4, 1), "Abstenção") # a voting with no bill
      Vote.create!(voting: create(:voting), deputy: create(:deputy), choice: "Sim") # somebody else's

      expect(page.votes.map { [ _1.choice, _1.voted_on, _1.bill&.number ] }).to eq(
        [ [ "Abstenção", Date.new(2026, 4, 1), nil ], [ "Sim", Date.new(2026, 3, 1), 1 ], [ "Sim", Date.new(2026, 2, 1), 2 ] ]
      )
      expect(page.votes.second.bill).to have_attributes(external_id: 501, type_code: "PL", year: 2024, summary: "Bill 1")
      expect(page.more_votes).to be(false)
    end

    it "gives a page of ten, and says there are more" do
      11.times { |i| vote(Date.new(2026, 1, 1) + i, "Sim", bill(i + 1)) }

      expect(page.votes.size).to eq(10)
      expect(page.votes.first.voted_on).to eq(Date.new(2026, 1, 11))
      expect(page.more_votes).to be(true)
    end

    it "takes the first bill of a voting that is about several" do
      vote(Date.new(2026, 1, 1), "Sim", bill(7), bill(3))

      expect(page.votes.first.bill.number).to eq(7) # the lower id, as ever
    end

    it "says whether the history of votings is complete" do
      allow(VotingPlan).to receive(:complete?).and_return(false)

      expect(page.votes_history_complete).to be(false)
    end
  end

  describe "the declarations" do
    it "are the totals of the assets by election, newest first, one per election" do
      create(:candidacy, deputy: deputy, election_year: 2018, assets_total_cents: 100)
      create(:candidacy, deputy: deputy, election_year: 2022, assets_total_cents: 300)
      create(:candidacy, deputy: deputy, election_year: 2022, assets_total_cents: 250) # a second candidacy that year
      create(:candidacy, deputy: deputy, election_year: 2014, assets_total_cents: nil) # assets not imported yet
      create(:candidacy, deputy: create(:deputy), election_year: 2010, assets_total_cents: 999)

      expect(page.declarations.map { [ _1.election_year, _1.assets_total_cents ] }).to eq([ [ 2022, 250 ], [ 2018, 100 ] ])
    end
  end

  it "runs one query, however much the page shows" do
    create(:office_period, deputy: deputy, started_on: Date.new(2023, 2, 1))
    allow(VotingPlan).to receive(:complete?).and_return(true)
    queries = 0
    counter = ->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" }

    ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { described_class.call(deputy.id, today: today) }

    expect(queries).to eq(1)
  end

  it "brings the latest visible news about the deputy, and says whether there is more" do
    (described_class::NEWS + 1).times do |i|
      article = create(:news_article, title: "Notícia #{i}", published_at: today - i)
      DeputyNewsArticle.create!(deputy: deputy, news_article: article, score: 1, matched_text: "x",
                                classifier_version: "rules-1")
    end

    expect(page.news.map(&:title)).to eq((0...described_class::NEWS).map { |i| "Notícia #{i}" })
    expect(page.more_news).to be(true)
  end
end
