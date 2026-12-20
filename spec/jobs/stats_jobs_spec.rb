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

      expect { described_class.perform_now(deputy.external_id) }.to have_enqueued_job(described_class).with(deputy.external_id, 2)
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

      expect { described_class.perform_now(deputy.external_id, 2026, 5) }.to have_enqueued_job(described_class).with(deputy.external_id, 2026, 5, 2)
      expect(ExpenseMonth.find_by!(deputy: deputy, year: 2026, month: 5).total_cents).to eq(1000)
    end
  end

  describe ScheduleStatsFetchesJob do
    def queued = enqueued_jobs.map { |j| j["job_class"] }.tally

    it "queues a slice of every source without calling the API itself" do
      create(:office_period, deputy: deputy, started_on: Date.current.beginning_of_month)
      create(:proposition, status_fetched_at: nil)

      described_class.perform_now

      expect(queued).to include("FetchDeputyHistoryJob" => 1, "FetchDeputyPropositionsJob" => 1, "FetchPropositionStatusJob" => 1, "FetchExpensesJob" => 1)
    end

    it "marks what it queued, so the next run doesn't queue it again" do
      create(:office_period, deputy: deputy, started_on: Date.current.beginning_of_month)
      create(:proposition)

      described_class.perform_now
      clear_enqueued_jobs
      described_class.perform_now

      expect(queued).to be_empty
    end

    it "limits statuses and spending to STATS_BATCH, newest bills first" do
      create(:office_period, deputy: deputy, started_on: Date.new(2026, 1, 1))
      old = create(:proposition, presented_on: Date.new(2020, 1, 1))
      recent = create(:proposition, presented_on: Date.new(2026, 1, 1))
      stub_const("ENV", ENV.to_h.merge("STATS_BATCH" => "1"))

      described_class.perform_now

      expect(queued["FetchExpensesJob"]).to eq(1)
      statuses = enqueued_jobs.select { |j| j["job_class"] == "FetchPropositionStatusJob" }
      expect(statuses.map { |j| j["arguments"].first }).to eq([ recent.external_id ])
      expect(old.reload.status_requested_at).to be_nil
    end

    it "can itself be queued, as the cron entry does (perform_later)" do
      expect { described_class.perform_later }.to have_enqueued_job(described_class)
      expect { perform_enqueued_jobs(only: described_class) }.not_to raise_error
    end

    it "staggers the jobs just under the throttle's rate" do
      3.times { create(:deputy) }
      described_class.perform_now

      waits = enqueued_jobs.map { |j| j["scheduled_at"] }.compact
      expect(waits.uniq.size).to be > 1
    end
  end

  it "is on the recurring schedule" do
    entry = Rails.application.config.x.sidekiq_schedule.fetch("schedule_stats_fetches")
    expect(entry).to include("class" => "ScheduleStatsFetchesJob", "cron" => "*/10 * * * *")
  end
end
