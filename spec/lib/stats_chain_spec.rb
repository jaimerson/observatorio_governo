require "rails_helper"

RSpec.describe StatsChain do
  include ActiveJob::TestHelper

  let(:today) { Date.new(2026, 12, 20) }
  let(:deputy) { create(:deputy, history_fetched_at: 1.hour.ago, propositions_fetched_at: 1.hour.ago) }
  let(:current) { described_class::Scope.new(:current, nil) }
  let(:auto) { described_class::Scope.new(:history, :auto) }

  def step(deputy = self.deputy, scope: current) = described_class.next_step(deputy, scope: scope, today: today)

  def month(year, month_number, **attributes) = create(:expense_month, deputy: deputy, year: year, month: month_number, fetched_at: Time.current, **attributes)

  def author(presented_on, **attributes)
    create(:proposition, presented_on: presented_on, **attributes).tap { |bill| deputy.proposition_authorships.create!(proposition: bill) }
  end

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

  describe "the current window (this month)" do
    before { create(:office_period, deputy: deputy, started_on: Date.new(2020, 1, 1)) }

    it "checks the bills presented this month, newest first, and leaves older ones for the history" do
      older = author(Date.new(2026, 11, 30))
      early = author(Date.new(2026, 12, 2))
      late = author(Date.new(2026, 12, 15))

      expect(step).to have_attributes(kind: :status, arguments: [ late.external_id ])
      late.update!(status_code: 915, status_fetched_at: Time.current)
      expect(step.arguments).to eq([ early.external_id ])
      early.update!(status_code: 915, status_fetched_at: Time.current)
      expect(step).to have_attributes(kind: :expenses) # `older` belongs to the history
      expect(older.status_fetched_at).to be_nil
    end

    it "fetches only this month's spending" do
      expect(step).to have_attributes(kind: :expenses, arguments: [ deputy.external_id, 2026, 12 ])
      month(2026, 12)

      expect(step).to be_nil
    end

    it "is done when this month is fetched" do
      month(2026, 12)
      expect(step).to be_nil
    end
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

  describe "the history window, a batch at a time" do
    before do
      deputy.update!(history_fetched_at: 3.weeks.ago, propositions_fetched_at: 3.weeks.ago)
      create(:office_period, deputy: deputy, started_on: Date.new(2026, 1, 1)) # 11 months before this one
    end

    it "needs the office periods and bill list to exist, but doesn't refresh them" do
      expect(step.kind).to eq(:history) # the current window would refresh them
      expect(step(scope: auto)).to have_attributes(kind: :expenses)
    end

    it "takes the newest BATCH_MONTHS months and stops there: the floor is fixed once the batch starts" do
      expect(described_class.batch_floor(deputy, today: today)).to eq(Date.new(2026, 9, 1))

      expect { described_class.advance(deputy, scope: auto, today: today) }
        .to have_enqueued_job(FetchExpensesJob).with(deputy.external_id, 2026, 11, chain_deputy: deputy.external_id, chain_window: "history:2026-09-01")

      [ 11, 10, 9 ].each { |m| month(2026, m) }
      floor_9 = described_class::Scope.new(:history, Date.new(2026, 9, 1))
      expect(step(scope: floor_9)).to be_nil # the next batch (August and older) is for the next run
    end

    it "checks the status of the bills presented in the batch, not of older ones" do
      inside = author(Date.new(2026, 10, 10))
      outside = author(Date.new(2026, 3, 3))
      floor = described_class::Scope.new(:history, Date.new(2026, 9, 1))

      expect(step(scope: floor)).to have_attributes(kind: :status, arguments: [ inside.external_id ])
      inside.update!(status_code: 915, status_fetched_at: Time.current)
      expect(step(scope: floor).kind).to eq(:expenses)
      expect(outside.status_fetched_at).to be_nil
    end

    it "does not mark the deputy done while older months are left, but does when nothing is" do
      expect { described_class.finish(deputy, :history, today: today) }.not_to(change { deputy.reload.backfill_completed_at })

      (1..11).each { |m| month(2026, m) }
      described_class.finish(deputy, :history, today: today)
      expect(deputy.reload.backfill_completed_at).to be_present
    end

    it "takes everything that is left in the last batch, bills without a date included" do
      (1..9).each { |m| month(2026, m) }
      undated = author(nil)
      old = author(Date.new(2019, 1, 1))

      expect(described_class.batch_floor(deputy, today: today)).to be_nil
      statuses = []
      while (s = step(scope: described_class::Scope.new(:history, :none)))&.kind == :status
        statuses << s.arguments.first
        Proposition.find_by!(external_id: s.arguments.first).update!(status_code: 915, status_fetched_at: Time.current)
      end
      expect(statuses).to contain_exactly(undated.external_id, old.external_id)
    end

    it "keeps the deputy open while a month has failed (it is retried after the cool-down)" do
      (1..10).each { |m| month(2026, m) }
      create(:expense_month, deputy: deputy, year: 2026, month: 11, failed_at: 1.hour.ago)

      expect(described_class.more_history?(deputy, today: today)).to be(true)
    end

    it "moves on to nothing when a step fails for good, leaving the deputy open" do
      expect { described_class.skip(deputy, scope: auto, today: today) }.not_to have_enqueued_job
      expect(deputy.reload.backfill_completed_at).to be_nil
    end
  end

  describe described_class::Scope do
    it "round-trips through the string a job carries" do
      [ "current", "history:auto", "history:none", "history:2024-03-01" ].each do |text|
        expect(described_class.parse(text).to_s).to eq(text)
      end
    end

    it "treats anything unknown as the safe choice" do
      expect(described_class.parse(nil)).to eq(described_class.new(:current, nil))
      expect(described_class.parse("history:garbage")).to eq(described_class.new(:history, :auto))
      expect(described_class.parse("history")).to eq(described_class.new(:history, :auto))
    end
  end
end
