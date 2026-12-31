require "rails_helper"

RSpec.describe "Backfilling the time bills were presented" do
  include ActiveJob::TestHelper

  def bill(external_id, **attributes)
    Proposition.create!(external_id: external_id, type_code: "PL", presented_on: Date.new(2025, 4, 25), **attributes)
  end

  it "asks for a batch of those without one, once, and stores what comes back" do
    missing = bill(1)
    vanished = bill(2)
    bill(3, presented_at: Time.zone.local(2025, 1, 1, 9))
    client = instance_double(Camara::Client)
    allow(Camara::Client).to receive(:new).and_return(client)
    allow(client).to receive(:propositions).with([ 2, 1 ]).and_return("dados" => [ 1, 99 ].map do |id|
      { "id" => id, "siglaTipo" => "PL", "numero" => id, "ano" => 2025, "ementa" => "E",
        "dataApresentacao" => "2025-04-25T13:02" }
    end)

    perform_enqueued_jobs { SchedulePropositionTimesJob.perform_now }
    perform_enqueued_jobs { SchedulePropositionTimesJob.perform_now }

    expect(client).to have_received(:propositions).once
    expect(missing.reload.presented_at).to eq(Time.zone.local(2025, 4, 25, 13, 2))
    expect(vanished.reload.presented_at).to be_nil
    expect(Proposition.count).to eq(3) # nothing added
  end

  it "keeps no time for a date without one" do
    row = PropositionImporter.attributes_from_api("id" => 1, "siglaTipo" => "PL", "dataApresentacao" => "2025-04-25")

    expect(row).to include(presented_on: Date.new(2025, 4, 25), presented_at: nil)
  end
end
