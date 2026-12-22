require "rails_helper"

RSpec.describe FetchLegislatureMembersJob do
  include ActiveJob::TestHelper

  let(:client) { instance_double(Camara::Client) }
  let!(:old) { create(:legislature, external_id: 51, starts_on: Date.new(1999, 2, 1), ends_on: Date.new(2003, 1, 31)) }
  let!(:current) { create(:legislature, external_id: 57, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31), members_fetched_at: 1.hour.ago) }
  let!(:ours) { create(:deputy, external_id: 73433) }

  before { allow(Camara::Client).to receive(:new).and_return(client) }

  def page(ids, last: true) = { "dados" => ids.map { |id| { "id" => id } }, "links" => last ? [ { "rel" => "self" } ] : [ { "rel" => "next" } ] }

  it "stores memberships for our deputies only, marks the legislature done and moves on to the next missing one" do
    allow(client).to receive(:deputies).with(page: 1, legislature: 51).and_return(page([ 73433, 999_999 ]))

    expect { described_class.perform_now }.not_to have_enqueued_job # nothing else is missing
    expect(ours.legislature_memberships.map(&:legislature)).to eq([ old ])
    expect(old.reload.members_fetched_at).to be_present
  end

  it "pages through a long list one call at a time" do
    allow(client).to receive(:deputies).with(page: 1, legislature: 51).and_return(page([ 73433 ], last: false))

    expect { described_class.perform_now }.to have_enqueued_job(described_class).with(51, 2)
    expect(old.reload.members_fetched_at).to be_nil
  end

  it "reopens the history of a deputy found in a legislature we did not know about" do
    recent = create(:legislature, external_id: 53, starts_on: Date.new(2007, 2, 1), ends_on: Date.new(2011, 1, 31))
    ours.update!(backfill_completed_at: 1.day.ago)
    allow(client).to receive(:deputies).and_return(page([ 73433 ]))

    described_class.perform_now(recent.external_id)

    expect(ours.reload.backfill_completed_at).to be_nil
  end

  it "refreshes the current legislature daily" do
    current.update!(members_fetched_at: 2.days.ago)
    old.update!(members_fetched_at: 1.year.ago)

    expect(described_class.pending.to_a).to eq([ current ])
  end
end
