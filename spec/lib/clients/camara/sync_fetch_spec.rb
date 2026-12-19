require "rails_helper"

RSpec.describe Camara::SyncFetch do
  let(:client) { instance_double(Camara::Client) }
  let(:out) { StringIO.new }
  let(:fetch) { described_class.new(client: client, out: out) }
  let(:last_page) { [ { "rel" => "self" } ] }

  before { allow(Camara::Patiently).to receive(:sleep) }

  it "walks every page, waiting out the throttle, and reports the total" do
    calls = 0
    allow(client).to receive(:deputies) do |page:|
      calls += 1
      raise Camara::Throttled.new(0.1) if calls == 1

      page == 1 ? { "dados" => [ { "id" => 1, "nome" => "A" } ], "links" => [ { "rel" => "next" } ] } : { "dados" => [ { "id" => 2, "nome" => "B" } ], "links" => last_page }
    end

    fetch.fetch_deputies

    expect(Deputy.pluck(:name)).to contain_exactly("A", "B")
    expect(out.string).to include("deputies: 2")
  end

  it "fetches details only for deputies that need them" do
    stale = create(:deputy)
    create(:deputy, details_fetched_at: 1.hour.ago)
    allow(client).to receive(:deputy).with(stale.external_id).and_return(
      "dados" => { "id" => stale.external_id, "nomeCivil" => "CIVIL", "ultimoStatus" => {} }
    )

    fetch.fetch_deputy_details

    expect(stale.reload.civil_name).to eq("CIVIL")
    expect(out.string).to include("deputy details: 1/1")
  end

  it "says so when there is nothing to do" do
    fetch.fetch_deputy_details

    expect(out.string).to include("nothing to do")
  end
end
