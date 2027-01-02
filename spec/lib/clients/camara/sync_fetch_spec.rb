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

    allow(client).to receive(:photo?).with(stale.photo_url).and_return(false)

    fetch.fetch_deputy_details

    expect(stale.reload).to have_attributes(civil_name: "CIVIL", photo_available: false)
    expect(out.string).to include("deputy details: 1/1")
  end

  it "says so when there is nothing to do" do
    fetch.fetch_deputy_details

    expect(out.string).to include("nothing to do")
  end

  describe "#fetch_votings" do
    let!(:deputy) { create(:deputy) }
    let(:listing) do
      { "dados" => [ { "id" => "1-1", "data" => "2020-05-05", "dataHoraRegistro" => "2020-05-05T15:00:00" } ], "links" => last_page }
    end

    it "lists the month, fetches the votes and the bills, and the status of a new project" do
      allow(client).to receive(:votings).and_return(listing)
      allow(client).to receive(:voting_votes).with("1-1")
        .and_return("dados" => [ { "tipoVoto" => "Sim", "deputado_" => { "id" => deputy.external_id } } ])
      allow(client).to receive(:voting).with("1-1")
        .and_return("dados" => { "proposicoesAfetadas" => [ { "id" => 77, "siglaTipo" => "PL", "numero" => 5, "ano" => 2020 } ] })
      allow(client).to receive(:proposition).with(77)
        .and_return("dados" => { "statusProposicao" => { "codSituacao" => 1140, "descricaoSituacao" => "Norma" } })
      allow(client).to receive(:proposition_authors).with(77)
        .and_return("dados" => [ { "uri" => "https://x/deputados/#{deputy.external_id}" } ])

      fetch.fetch_votings(months: [ [ 2020, 5 ] ])

      expect(Vote.count).to eq(1)
      expect(Proposition.find_by!(external_id: 77).status_code).to eq(1140)
      expect(deputy.propositions.pluck(:external_id)).to eq([ 77 ])
      expect(VotingMonth.find_by!(year: 2020, month: 5)).to have_attributes(listed_at: be_present, completed_at: be_present)
    end
  end
end
