require "rails_helper"

# Bills that moved get their status again, whenever they were presented and whoever wrote them.
RSpec.describe "Moved bills" do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:client) { instance_double(Camara::Client) }
  let(:today) { Date.new(2026, 5, 15) }

  before { allow(Camara::Client).to receive(:new).and_return(client) }
  around { |example| travel_to(today.in_time_zone + 12.hours) { example.run } }

  def page(*ids, more: false)
    { "dados" => ids.map { |id| { "id" => id } }, "links" => (more ? [ { "rel" => "next" } ] : []) }
  end

  def status(code) = { "dados" => { "statusProposicao" => { "codSituacao" => code } } }

  it "counts a bill presented last year and approved today by a deputy on leave" do
    legislature = create(:legislature, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31))
    deputy = create(:deputy, situation: "Licença", legislature: legislature, propositions_fetched_at: Time.current)
    bill = create(:proposition, presented_on: Date.new(2025, 4, 1), status_code: 924, status_fetched_at: 2.months.ago)
    deputy.propositions << bill
    allow(client).to receive(:moved_propositions).and_return(page(bill.external_id, 999_999))
    allow(client).to receive(:proposition).with(bill.external_id).and_return(status(Proposition::BECAME_LAW))

    perform_enqueued_jobs { FetchMovedPropositionsJob.perform_later }

    expect(DeputyPageQuery.call(deputy.id).stats.bills.approved).to eq(1)
    expect(bill.reload.status_recheck_at).to be_nil
  end

  it "reads from the last day reached, with an overlap, and remembers the new one after the last page" do
    SyncMark.reach!(FetchMovedPropositionsJob::MARK, today - 1)
    allow(client).to receive(:moved_propositions).and_return(page(more: true))

    expect { FetchMovedPropositionsJob.perform_now }
      .to have_enqueued_job(FetchMovedPropositionsJob).with("2026-05-12", "2026-05-15", 2)
    expect(SyncMark.reached(FetchMovedPropositionsJob::MARK)).to eq(today - 1)

    allow(client).to receive(:moved_propositions).and_return(page)
    FetchMovedPropositionsJob.perform_now("2026-05-12", "2026-05-15", 2)
    expect(SyncMark.reached(FetchMovedPropositionsJob::MARK)).to eq(today)
  end

  it "walks a long gap a window at a time" do
    SyncMark.reach!(FetchMovedPropositionsJob::MARK, today - 100)
    allow(client).to receive(:moved_propositions).and_return(page)

    perform_enqueued_jobs { FetchMovedPropositionsJob.perform_later }

    expect(SyncMark.reached(FetchMovedPropositionsJob::MARK)).to eq(today)
    expect(client).to have_received(:moved_propositions).at_least(4).times
  end

  it "leaves bills that are already law alone" do
    law = create(:proposition, status_code: Proposition::BECAME_LAW, status_fetched_at: 1.year.ago)

    expect(PropositionImporter.moved(page(law.external_id), retry_after: 1.day)).to be_empty
  end

  it "rechecks once, in batches, the open bills whose status is old" do
    require Rails.root.glob("db/data/*_recheck_old_bill_statuses.rb").first.to_s
    old = create(:proposition, status_code: 924, status_fetched_at: 1.month.ago)
    never_known = create(:proposition, status_code: nil, status_fetched_at: 1.month.ago)
    create(:proposition, status_code: 924, status_fetched_at: 1.day.ago)
    create(:proposition, status_code: 923, status_fetched_at: 1.month.ago)

    expect { RecheckOldBillStatuses.new.up }.not_to have_enqueued_job
    expect { ScheduleCatchUpJob.perform_now }.to have_enqueued_job(FetchPropositionStatusJob).twice
    expect(Proposition.where.not(status_recheck_at: nil)).to contain_exactly(old, never_known)

    clear_enqueued_jobs
    PropositionImporter.status(old.reload, status(924))
    PropositionImporter.status(never_known.reload, status(924))
    travel 2.days
    expect { ScheduleCatchUpJob.perform_now }.not_to have_enqueued_job(FetchPropositionStatusJob)
  end

  it "is part of the daily chain, after the deputies" do
    allow(client).to receive(:deputies).and_return("dados" => [], "links" => [])

    expect { FetchDeputiesJob.perform_now }.to have_enqueued_job(FetchMovedPropositionsJob)
  end
end
