require "rails_helper"

# The statistics sources: office periods, authored bills, bill statuses and monthly spending.
RSpec.describe "Statistics fetch jobs" do
  include ActiveJob::TestHelper

  let(:client) { instance_double(Camara::Client) }
  let(:last_page) { [ { "rel" => "self" } ] }
  let(:next_page) { [ { "rel" => "next" } ] }
  let!(:deputy) { create(:deputy) }

  before { allow(Camara::Client).to receive(:new).and_return(client) }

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

      expect { described_class.perform_now(deputy.external_id) }.to have_enqueued_job(described_class).with(deputy.external_id, 2, chain_deputy: nil)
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
      allow(client).to receive(:deputy_expenses).with(deputy.external_id, year: 2026, month: 5, page: 1)
        .and_return("dados" => [ { "valorDocumento" => 10.0, "valorGlosa" => 0.0 } ], "links" => next_page)

      expect { described_class.perform_now(deputy.external_id, 2026, 5) }.to have_enqueued_job(described_class).with(deputy.external_id, 2026, 5, 2, chain_deputy: nil)
      expect(ExpenseMonth.find_by!(deputy: deputy, year: 2026, month: 5).total_cents).to eq(1000)
    end
  end

  describe "as steps of the chain" do
    let!(:legislature) { create(:legislature, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31)) }

    it "queue the next step, worked out from what is stored" do
      allow(client).to receive(:deputy_history).and_return("dados" => [ { "dataHora" => "2023-02-01T12:05", "situacao" => "Exercício" } ])

      expect { FetchDeputyHistoryJob.perform_now(deputy.external_id, chain_deputy: deputy.external_id) }
        .to have_enqueued_job(FetchDeputyPropositionsJob).with(deputy.external_id, chain_deputy: deputy.external_id)
    end

    it "keep paging a list before moving on" do
      allow(client).to receive(:deputy_propositions).and_return("dados" => [], "links" => next_page)

      expect { FetchDeputyPropositionsJob.perform_now(deputy.external_id, chain_deputy: deputy.external_id) }
        .to have_enqueued_job(FetchDeputyPropositionsJob).with(deputy.external_id, 2, chain_deputy: deputy.external_id)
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
    def queued = enqueued_jobs.map { |j| j["job_class"] }.tally

    let!(:legislature) { create(:legislature, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31)) }

    it "queues older bills and months before this legislature, and leaves the current one to the chain" do
      create(:office_period, deputy: deputy, started_on: Date.new(2020, 1, 1))
      old = create(:proposition, presented_on: Date.new(2021, 5, 1))
      create(:proposition, presented_on: Date.new(2025, 5, 1))

      described_class.perform_now

      statuses = enqueued_jobs.select { |j| j["job_class"] == "FetchPropositionStatusJob" }
      expect(statuses.map { |j| j["arguments"].first }).to eq([ old.external_id ])
      months = enqueued_jobs.select { |j| j["job_class"] == "FetchExpensesJob" }.map { |j| j["arguments"].first(3) }
      expect(months.size).to eq(37) # Jan 2020 .. Jan 2023
      expect(months.first).to eq([ deputy.external_id, 2023, 1 ])
    end

    it "marks what it queued, so the next run doesn't queue it again" do
      create(:office_period, deputy: deputy, started_on: Date.new(2022, 12, 1))
      create(:proposition, presented_on: Date.new(2021, 5, 1))

      described_class.perform_now
      clear_enqueued_jobs
      described_class.perform_now

      expect(queued).to be_empty
    end

    it "can itself be queued, as the cron entry does (perform_later)" do
      expect { described_class.perform_later }.to have_enqueued_job(described_class)
      expect { perform_enqueued_jobs(only: described_class) }.not_to raise_error
    end

    it "limits each step to STATS_BATCH and staggers the jobs" do
      create(:office_period, deputy: deputy, started_on: Date.new(2020, 1, 1))
      stub_const("ENV", ENV.to_h.merge("STATS_BATCH" => "2"))

      described_class.perform_now

      expect(queued["FetchExpensesJob"]).to eq(2)
      expect(enqueued_jobs.filter_map { |j| j["scheduled_at"] }.uniq.size).to be > 1
    end
  end

  describe FetchCurrentStatsJob do
    it "starts the chain at the first deputy that needs something" do
      expect { described_class.perform_now }.to have_enqueued_job(FetchDeputyHistoryJob).with(deputy.external_id, chain_deputy: deputy.external_id)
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
