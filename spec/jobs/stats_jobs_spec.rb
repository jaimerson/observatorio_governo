require "rails_helper"

# The statistics sources: office periods, authored bills, bill statuses and monthly spending.
RSpec.describe "Statistics fetch jobs" do
  include ActiveJob::TestHelper

  let(:client) { instance_double(Camara::Client) }
  let(:last_page) { [ { "rel" => "self" } ] }
  let(:next_page) { [ { "rel" => "next" } ] }
  let!(:deputy) { create(:deputy) }

  before { allow(Camara::Client).to receive(:new).and_return(client) }

  it "tries the one-off history refetch again on a later day, a limited number of times" do
    deputy = create(:deputy)

    expect { FetchDeputyHistoryJob.new(deputy.external_id, tries_left: 2).give_up(Camara::Error.new) }
      .to have_enqueued_job(FetchDeputyHistoryJob).with(deputy.external_id, tries_left: 1)
      .at(a_value_within(1.minute).of(1.day.from_now))
    expect { FetchDeputyHistoryJob.new(deputy.external_id, tries_left: 0).give_up(Camara::Error.new) }
      .not_to have_enqueued_job
  end

  it "FetchDeputyHistoryJob stores the periods" do
    allow(client).to receive(:deputy_history).with(deputy.external_id)
      .and_return("dados" => [ { "dataHora" => "2023-02-01T12:05", "situacao" => "Exercício" } ])

    FetchDeputyHistoryJob.perform_now(deputy.external_id)

    expect(deputy.office_periods.count).to eq(1)
  end

  describe FetchDeputyPropositionsJob do
    let(:item) { { "id" => 1, "siglaTipo" => "PL", "dataApresentacao" => "2025-01-01T00:00" } }

    it "stores a page and queues the next while there is one" do
      allow(client).to receive(:deputy_propositions).with(deputy.external_id, page: 1).and_return("dados" => [ item ], "links" => next_page)

      expect { described_class.perform_now(deputy.external_id) }.to have_enqueued_job(described_class).with(deputy.external_id, 2, chain_deputy: nil, chain_window: nil)
      expect(deputy.reload.propositions_fetched_at).to be_nil
    end

    it "marks the deputy done on the last page" do
      allow(client).to receive(:deputy_propositions).and_return("dados" => [ item ], "links" => last_page)

      described_class.perform_now(deputy.external_id)

      expect(deputy.reload.propositions_fetched_at).to be_present
      expect(deputy.propositions.count).to eq(1)
    end
  end

  it "FetchPropositionStatusJob stores the status" do
    bill = create(:proposition)
    allow(client).to receive(:proposition).with(bill.external_id).and_return("dados" => { "statusProposicao" => { "codSituacao" => 1140, "descricaoSituacao" => "x" } })

    FetchPropositionStatusJob.perform_now(bill.external_id)

    expect(bill.reload.status_code).to eq(1140)
  end

  describe FetchExpensesJob do
    it "sums a month and queues the next page while there is one" do
      allow(client).to receive(:deputy_expenses).with(deputy.external_id, year: 2026, month: 5, page: 1, legislature: nil)
        .and_return("dados" => [ { "valorDocumento" => 10.0, "valorGlosa" => 0.0 } ], "links" => next_page)

      expect { described_class.perform_now(deputy.external_id, 2026, 5) }.to have_enqueued_job(described_class).with(deputy.external_id, 2026, 5, 2, chain_deputy: nil, chain_window: nil)
      expect(ExpenseMonth.find_by!(deputy: deputy, year: 2026, month: 5).total_cents).to eq(1000)
    end
  end

  describe "a month the API cannot answer" do
    include ActiveJob::TestHelper

    let!(:legislature) { create(:legislature, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31)) }
    let(:today) { Date.new(2026, 5, 15) }

    before do
      create(:office_period, deputy: deputy, started_on: Date.new(2024, 1, 1), ended_on: nil)
      deputy.update!(history_fetched_at: Time.current, propositions_fetched_at: Time.current)
    end

    it "is marked failed once the job gives up, and the deputy's other months carry on" do
      job = FetchExpensesJob.new(deputy.external_id, 2024, 3, chain_deputy: deputy.external_id, chain_window: "current")

      expect { job.give_up(Camara::Error.new("504")) }.to have_enqueued_job(FetchExpensesJob)
        .with(deputy.external_id, satisfy { |y| y }, satisfy { |m| m }, chain_deputy: deputy.external_id, chain_window: "current")
      expect(ExpenseMonth.find_by!(deputy: deputy, year: 2024, month: 3).failed_at).to be_present
    end

    it "is not picked again until the cool-down has passed, and not by the plan's next month either" do
      ExpenseMonth.create!(deputy: deputy, year: 2026, month: 5, failed_at: 1.hour.ago)
      expect(ExpensePlan.next_for(deputy, window: :current, today: today)).to be_nil

      ExpenseMonth.find_by!(deputy: deputy, year: 2026, month: 5).update!(failed_at: 7.hours.ago)
      expect(ExpensePlan.next_for(deputy, window: :current, today: today)).to have_attributes(year: 2026, month: 5)
    end

    it "is cleared when the month is fetched after all" do
      ExpenseMonth.create!(deputy: deputy, year: 2026, month: 5, failed_at: 7.hours.ago)
      allow(client).to receive(:deputy_expenses).and_return("dados" => [])

      FetchExpensesJob.perform_now(deputy.external_id, 2026, 5)

      expect(ExpenseMonth.find_by!(deputy: deputy, year: 2026, month: 5)).to have_attributes(failed_at: nil, fetched_at: be_present)
    end
  end

  describe "as steps of the chain" do
    let!(:legislature) { create(:legislature, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31)) }

    it "queue the next step, worked out from what is stored" do
      allow(client).to receive(:deputy_history).and_return("dados" => [ { "dataHora" => "2023-02-01T12:05", "situacao" => "Exercício" } ])

      expect { FetchDeputyHistoryJob.perform_now(deputy.external_id, chain_deputy: deputy.external_id) }
        .to have_enqueued_job(FetchDeputyPropositionsJob).with(deputy.external_id, chain_deputy: deputy.external_id, chain_window: "current")
    end

    it "keep paging a list before moving on" do
      allow(client).to receive(:deputy_propositions).and_return("dados" => [], "links" => next_page)

      expect { FetchDeputyPropositionsJob.perform_now(deputy.external_id, chain_deputy: deputy.external_id) }
        .to have_enqueued_job(FetchDeputyPropositionsJob).with(deputy.external_id, 2, chain_deputy: deputy.external_id, chain_window: nil)
    end

    it "know which deputy's chain they belong to, so a failure can move on to the next deputy" do
      job = FetchDeputyHistoryJob.new(deputy.external_id, chain_deputy: deputy.external_id)
      expect(job.chained_deputy).to eq(deputy)
      expect(FetchDeputyHistoryJob.new(deputy.external_id).chained_deputy).to be_nil
    end

    it "do nothing more when run on their own (the backfill, the console)" do
      allow(client).to receive(:deputy_history).and_return("dados" => [])

      expect { FetchDeputyHistoryJob.perform_now(deputy.external_id) }.not_to have_enqueued_job
    end
  end

  describe ScheduleStatsBackfillJob do
    def waits = enqueued_jobs.select { |j| j["job_class"] == "FetchDeputyBackfillJob" }.map { |j| [ j["arguments"].first, j["scheduled_at"] ] }

    let!(:deputies) { create_list(:deputy, 3) }

    before { Deputy.where.not(id: deputies).destroy_all }

    it "queues the next batch of a few deputies whose history isn't done, a few seconds apart" do
      create(:deputy, backfill_completed_at: 1.hour.ago) # done

      expect(described_class.queue_deputies(limit: 2)).to eq(2)

      queued = waits
      expect(queued.map(&:first)).to eq(deputies.first(2).map(&:external_id))
      first, second = queued.map { |_, at| Time.zone.parse(at) }
      expect(second - first).to be_within(1).of(described_class::SPACING)
    end

    it "marks them, so the next run takes the following ones" do
      described_class.queue_deputies(limit: 2)
      clear_enqueued_jobs

      described_class.queue_deputies(limit: 2)

      expect(waits.map(&:first)).to eq([ deputies.last.external_id ])
    end

    it "comes back to a deputy once its claim has run out, the one asked for longest ago first" do
      deputies.first.update!(backfill_requested_at: 2.hours.ago)
      deputies.second.update!(backfill_requested_at: 5.hours.ago)
      deputies.last.update!(backfill_requested_at: 5.minutes.ago)

      described_class.queue_deputies(limit: 5)

      expect(waits.map(&:first)).to eq([ deputies.second, deputies.first ].map(&:external_id))
    end

    it "can itself be queued, as the cron entry does (perform_later), and honours STATS_BACKFILL_DEPUTIES" do
      stub_const("ENV", ENV.to_h.merge("STATS_BACKFILL_DEPUTIES" => "1"))

      expect { described_class.perform_later }.to have_enqueued_job(described_class)
      expect { perform_enqueued_jobs(only: described_class) }.not_to raise_error
      expect(waits.size).to eq(1)
    end
  end

  describe FetchDeputyBackfillJob do
    let(:today) { Date.current }

    before { deputy.update!(history_fetched_at: 1.day.ago, propositions_fetched_at: 1.day.ago) }

    it "starts a batch: the status of the bills presented in the newest months, then those months' spending" do
      first_of_month = today.beginning_of_month
      create(:office_period, deputy: deputy, started_on: first_of_month << 12)
      old = create(:proposition, presented_on: first_of_month << 1)
      deputy.proposition_authorships.create!(proposition: old)
      floor = (first_of_month << 3).iso8601

      expect { described_class.perform_now(deputy.external_id) }
        .to have_enqueued_job(FetchPropositionStatusJob).with(old.external_id, chain_deputy: deputy.external_id, chain_window: "history:#{floor}")

      old.update!(status_code: 915, status_fetched_at: Time.current)
      expect { described_class.perform_now(deputy.external_id) }
        .to have_enqueued_job(FetchExpensesJob).with(deputy.external_id, (first_of_month << 1).year, (first_of_month << 1).month, chain_deputy: deputy.external_id, chain_window: a_string_starting_with("history:"))
    end

    it "marks the deputy done, and never moves on to another deputy, when nothing older is left" do
      create(:deputy)

      expect { described_class.perform_now(deputy.external_id) }.not_to have_enqueued_job
      expect(deputy.reload.backfill_completed_at).to be_present
    end
  end

  describe FetchCurrentStatsJob do
    it "starts the chain at the first deputy that needs something" do
      expect { described_class.perform_now }.to have_enqueued_job(FetchDeputyHistoryJob).with(deputy.external_id, chain_deputy: deputy.external_id, chain_window: "current")
    end

    it "is queued by the daily chain after the deputy details" do
      allow(client).to receive(:deputies).and_return("dados" => [], "links" => last_page)
      expect { FetchDeputiesJob.perform_now }.to have_enqueued_job(described_class)
    end
  end

  it "is on the recurring schedule" do
    entry = Rails.application.config.x.sidekiq_schedule.fetch("schedule_stats_backfill")
    expect(entry).to include("class" => "ScheduleStatsBackfillJob", "cron" => "*/10 * * * *")
  end
end
