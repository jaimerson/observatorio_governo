require "rails_helper"

# A job that is told to wait for its turn comes back at that time and goes straight through.
RSpec.describe "Throttle reservations in jobs" do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  let(:throttle) { instance_double(Camara::Throttle) }
  let(:deputy) { create(:deputy) }

  before do
    allow(Camara::Client).to receive(:default_throttle).and_return(throttle)
    stub_request(:get, /historico/).to_return(body: { dados: [] }.to_json)
  end

  it "is re-queued exactly at its turn, with the reservation, without extra jitter" do
    allow(throttle).to receive(:reserve).and_return([ 5.0, true ])

    freeze_time do
      FetchDeputyHistoryJob.perform_now(deputy.external_id)

      queued = enqueued_jobs.last
      expect(queued["job_class"]).to eq("FetchDeputyHistoryJob")
      expect(queued["reserved_slot"]).to be(true)
      expect(Time.zone.parse(queued["scheduled_at"]).to_f).to be_within(0.01).of(5.seconds.from_now.to_f)
    end
  end

  it "uses the reservation on its next run: no second trip to the throttle" do
    allow(throttle).to receive(:reserve).and_raise("must not ask")

    job = FetchDeputyHistoryJob.new(deputy.external_id)
    job.deserialize(job.serialize.merge("reserved_slot" => true))
    job.perform_now

    expect(deputy.reload.history_fetched_at).to be_present
  end

  it "when the line is too long, comes back later with jitter and no reservation" do
    allow(throttle).to receive(:reserve).and_return([ 90.0, false ])

    FetchDeputyHistoryJob.perform_now(deputy.external_id)

    queued = enqueued_jobs.last
    expect(queued["reserved_slot"]).to be(false)
    expect(Time.zone.parse(queued["scheduled_at"]) - Time.current).to be > 89
  end
end
