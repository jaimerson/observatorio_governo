require "rails_helper"

RSpec.describe StatsChain do
  include ActiveJob::TestHelper

  let(:today) { Date.new(2026, 12, 20) }
  let!(:legislature) { create(:legislature, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31)) }
  let(:deputy) { create(:deputy, history_fetched_at: 1.hour.ago, propositions_fetched_at: 1.hour.ago) }

  def step(deputy = self.deputy) = described_class.next_step(deputy, today: today)

  it "starts with the office periods, then the bills" do
    fresh = create(:deputy)
    expect(step(fresh)).to have_attributes(kind: :history, arguments: [ fresh.external_id ])

    fresh.update!(history_fetched_at: Time.current)
    expect(step(fresh).kind).to eq(:propositions)
  end

  it "refreshes the periods and the bill list weekly" do
    deputy.update!(history_fetched_at: 8.days.ago)
    expect(step.kind).to eq(:history)
  end

  it "then checks the bills of this legislature, newest first, and ignores older ones" do
    create(:office_period, deputy: deputy, started_on: Date.new(2026, 12, 1))
    create(:expense_month, deputy: deputy, year: 2026, month: 12)
    old = create(:proposition, presented_on: Date.new(2020, 1, 1))
    older_in_term = create(:proposition, presented_on: Date.new(2024, 1, 1))
    newer = create(:proposition, presented_on: Date.new(2026, 1, 1))
    [ old, older_in_term, newer ].each { |bill| deputy.proposition_authorships.create!(proposition: bill) }

    expect(step).to have_attributes(kind: :status, arguments: [ newer.external_id ])
    newer.update!(status_code: 915, status_fetched_at: Time.current)
    expect(step.arguments).to eq([ older_in_term.external_id ])
    older_in_term.update!(status_code: 915, status_fetched_at: Time.current)
    expect(step).to be_nil # `old` belongs to the backfill
  end

  it "then fetches this legislature's spending, newest month first" do
    create(:office_period, deputy: deputy, started_on: Date.new(2026, 10, 15))

    expect(step).to have_attributes(kind: :expenses, arguments: [ deputy.external_id, 2026, 12 ])
    create(:expense_month, deputy: deputy, year: 2026, month: 12)
    expect(step.arguments).to eq([ deputy.external_id, 2026, 11 ])
  end

  it "is done when nothing is missing" do
    create(:office_period, deputy: deputy, started_on: Date.new(2026, 12, 1))
    create(:expense_month, deputy: deputy, year: 2026, month: 12)

    expect(step).to be_nil
  end

  it "queues the step as a chain job, and moves past deputies that are complete" do
    done = create(:deputy, history_fetched_at: 1.hour.ago, propositions_fetched_at: 1.hour.ago)
    waiting = create(:deputy)

    expect { described_class.advance(done, today: today) }
      .to have_enqueued_job(FetchDeputyHistoryJob).with(waiting.external_id, chain_deputy: waiting.external_id, chain_window: "current")
  end

  it "ends quietly after the last deputy" do
    expect { described_class.advance(deputy, today: today) }.not_to have_enqueued_job
  end

  it "skips a deputy" do
    first = create(:deputy)
    second = create(:deputy)

    expect { described_class.skip(first, today: today) }.to have_enqueued_job(FetchDeputyHistoryJob).with(second.external_id, chain_deputy: second.external_id, chain_window: "current")
  end

  describe "the history window" do
    before { deputy.update!(history_fetched_at: 3.weeks.ago, propositions_fetched_at: 3.weeks.ago) }

    it "needs the office periods and bill list to exist, but doesn't refresh them" do
      expect(step.kind).to eq(:history) # the current window would refresh them
      expect(described_class.next_step(deputy, window: :history, today: today)).to be_nil
    end

    it "checks only bills from before this legislature, then the months before it" do
      create(:office_period, deputy: deputy, started_on: Date.new(2022, 12, 1), ended_on: Date.new(2023, 2, 10))
      old = create(:proposition, presented_on: Date.new(2020, 1, 1))
      current = create(:proposition, presented_on: Date.new(2025, 1, 1))
      [ old, current ].each { |bill| deputy.proposition_authorships.create!(proposition: bill) }

      expect(described_class.next_step(deputy, window: :history, today: today)).to have_attributes(kind: :status, arguments: [ old.external_id ])
      old.update!(status_code: 915, status_fetched_at: Time.current)
      expect(described_class.next_step(deputy, window: :history, today: today)).to have_attributes(kind: :expenses, arguments: [ deputy.external_id, 2023, 1 ])
    end

    it "ends with the deputy: marks it done and queues nothing else" do
      other = create(:deputy)

      expect { described_class.advance(deputy, window: :history, today: today) }.not_to have_enqueued_job
      expect(deputy.reload.backfill_completed_at).to be_present
      expect(other.reload.backfill_completed_at).to be_nil
    end

    it "moves on to nothing when a step fails for good" do
      expect { described_class.skip(deputy, window: :history, today: today) }.not_to have_enqueued_job
      expect(deputy.reload.backfill_completed_at).to be_present
    end
  end
end
