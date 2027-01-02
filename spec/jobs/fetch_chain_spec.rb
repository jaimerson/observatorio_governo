require "rails_helper"

# The daily refresh is a chain: states -> legislatures -> parties -> deputies -> details.
RSpec.describe "Câmara fetch chain" do
  include ActiveJob::TestHelper

  let(:client) { instance_double(Camara::Client) }
  let(:no_more_pages) { [ { "rel" => "self", "href" => "x" } ] }

  before { allow(Camara::Client).to receive(:new).and_return(client) }

  describe FetchStatesJob do
    it "stores states and queues legislatures" do
      allow(client).to receive(:states).and_return("dados" => [ { "cod" => "20", "sigla" => "SP", "nome" => "SÃO PAULO" } ])

      expect { described_class.perform_now }.to have_enqueued_job(FetchLegislaturesJob)
      expect(State.pluck(:abbreviation)).to eq([ "SP" ])
    end
  end

  describe FetchLegislaturesJob do
    it "stores legislatures and queues parties after the last page" do
      allow(client).to receive(:legislatures).with(page: 1).and_return(
        "dados" => [ { "id" => 57, "dataInicio" => "2023-02-01", "dataFim" => "2027-01-31" } ], "links" => no_more_pages
      )

      expect { described_class.perform_now }.to have_enqueued_job(FetchPartiesJob)
      expect(Legislature.pluck(:external_id)).to eq([ 57 ])
    end
  end

  describe FetchDeputiesJob do
    let!(:party) { create(:party, external_id: 5) }
    let(:item) do
      { "id" => 1, "nome" => "Ana", "uriPartido" => "https://x/partidos/5", "siglaUf" => "SP", "idLegislatura" => 57, "uri" => "https://x/1" }
    end

    it "stores deputies linked to their party" do
      allow(client).to receive(:deputies).with(page: 1).and_return("dados" => [ item ], "links" => no_more_pages)

      described_class.perform_now

      expect(Deputy.find_by!(external_id: 1).party).to eq(party)
    end

    it "queues the next page while there is one, without any detail jobs" do
      allow(client).to receive(:deputies).and_return("dados" => [ item ], "links" => [ { "rel" => "next" } ])

      expect { described_class.perform_now }.to have_enqueued_job(described_class).with(2)
      expect(enqueued_jobs.map { |j| j["job_class"] } - [ "FetchDeputiesJob" ]).to be_empty
    end

    it "after the last page, queues staggered detail jobs for parties and stale deputies only" do
      fresh = create(:deputy, details_fetched_at: 1.hour.ago)
      allow(client).to receive(:deputies).and_return("dados" => [ item ], "links" => no_more_pages)

      described_class.perform_now

      details = enqueued_jobs.select { |j| j["job_class"].end_with?("DetailJob") }
      expect(details.map { |j| [ j["job_class"], j["arguments"].first ] }).to eq(
        [ [ "FetchPartyDetailJob", 5 ], [ "FetchDeputyDetailJob", 1 ] ]
      )
      times = details.map { |j| Time.iso8601(j["scheduled_at"]) }
      expect(times).to eq(times.sort.uniq) # spread out, each one later than the last
      expect(details.map { |j| j["arguments"].first }).not_to include(fresh.external_id)
    end
  end

  describe FetchPartyMembersJob do
    before do
      create(:legislature, external_id: 51, starts_on: Date.new(1999, 2, 1), ends_on: Date.new(2003, 1, 31))
      create(:legislature, external_id: 56, starts_on: Date.new(2019, 2, 1), ends_on: Date.new(2023, 1, 31))
      create(:legislature, external_id: 57, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31))
    end

    def queued = enqueued_jobs.select { |j| j["job_class"] == "FetchPartyMembersJob" }.map { |j| j["arguments"] }

    it "asks for every list since 2003 under each of the party's ids, then only the missing and current ones" do
      party = create(:party, external_id: 37_906)

      described_class.enqueue_all
      expect(queued).to contain_exactly([ 37_906, 37_906, 56 ], [ 37_906, 37_906, 57 ], [ 37_906, 36_814, 56 ],
                                        [ 37_906, 36_814, 57 ])

      # One past list was read (and was empty); the other's job was given up on.
      allow(client).to receive(:party_members).and_return("dados" => [], "links" => [])
      described_class.perform_now(37_906, 37_906, 56)
      described_class.perform_now(37_906, 37_906, 57)
      clear_enqueued_jobs
      described_class.enqueue_all

      expect(queued).to contain_exactly([ 37_906, 37_906, 57 ], [ 37_906, 36_814, 56 ], [ 37_906, 36_814, 57 ])
      expect(PartyMemberFetch.where(party: party).count).to eq(2)
    end

    it "asks once for the lists of a party without seats, and not at all under an earlier name" do
      past = create(:party, external_id: 36_790, seated: false)
      create(:party, external_id: 36_814, seated: false) # PR, today's PL
      [ 56, 57 ].each do |number|
        PartyMemberFetch.create!(party: past, source_external_id: 36_790, legislature_number: number,
                                 fetched_at: Time.current)
      end

      described_class.enqueue_all

      expect(queued).to be_empty
    end

    it "stores a page, counts somebody under both ids once, and queues the next page" do
      party = create(:party, external_id: 37_906)
      allow(client).to receive(:party_members).and_return("dados" => [ { "id" => 7 }, { "id" => 8 } ],
                                                          "links" => [ { "rel" => "next" } ])

      described_class.perform_now(37_906, 37_906, 56)
      described_class.perform_now(37_906, 36_814, 56)

      expect(PartyLegislatureMember.bench_sizes(party)).to eq(56 => 2)
      expect(queued).to include([ 37_906, 36_814, 56, 2 ])
      expect(PartyMemberFetch.count).to eq(0) # not read to the last page yet
    end
  end

  describe FetchDeputiesJob, "when someone is gone from the list" do
    it "marks who is listed as in office, and refetches who no longer is" do
      gone = create(:deputy, listed_at: 1.day.ago, details_fetched_at: 1.hour.ago)
      allow(client).to receive(:deputies).and_return(
        "dados" => [ { "id" => 1, "nome" => "Ana", "uri" => "https://x/1" } ], "links" => no_more_pages
      )

      described_class.perform_now

      expect(Deputy.find_by!(external_id: 1)).to be_in_office
      expect(FetchDeputyDetailJob).to have_been_enqueued.with(gone.external_id)
    end
  end

  describe FetchPartyDetailJob do
    it "sets the party's leader" do
      party = create(:party, external_id: 5)
      allow(client).to receive(:party).with(5).and_return(
        "dados" => { "status" => { "lider" => { "uri" => "https://x/deputados/9", "nome" => "Líder", "uf" => "SP", "idLegislatura" => 57 } } }
      )

      described_class.perform_now(5)

      expect(party.reload.leader.external_id).to eq(9)
    end

    it "ignores parties that no longer exist" do
      expect { described_class.perform_now(404) }.not_to raise_error
    end

    it "retries later when throttled" do
      create(:party, external_id: 5)
      allow(client).to receive(:party).and_raise(Camara::Throttled.new(1.0))

      expect { described_class.perform_now(5) }.to have_enqueued_job(described_class).with(5)
    end
  end

  describe FetchDeputyDetailJob do
    it "stores the deputy's details" do
      allow(client).to receive(:deputy).with(1).and_return(
        "dados" => { "id" => 1, "nomeCivil" => "ANA", "ultimoStatus" => { "nome" => "Ana" } }
      )

      described_class.perform_now(1)

      expect(Deputy.find_by!(external_id: 1)).to have_attributes(civil_name: "ANA", details_fetched_at: be_present)
    end

    it "queues a check of their photo" do
      allow(client).to receive(:deputy).and_return(
        "dados" => { "id" => 1, "ultimoStatus" => { "nome" => "Ana", "urlFoto" => "https://www.camara.leg.br/a.jpg" } }
      )

      expect { described_class.perform_now(1) }.to have_enqueued_job(CheckDeputyPhotoJob).with(1)
    end

    it "does not take the API's word that someone from a legislature long over is in office" do
      create(:legislature, external_id: 51, starts_on: Date.new(1999, 2, 1), ends_on: Date.new(2003, 1, 31))
      allow(client).to receive(:deputy).and_return(
        "dados" => { "id" => 1, "ultimoStatus" => { "nome" => "Ana", "situacao" => "Exercício", "idLegislatura" => 51 } }
      )

      described_class.perform_now(1)

      expect(Deputy.find_by!(external_id: 1)).to have_attributes(situation: "Fim de Mandato", left_at: nil)
    end

    def detail(situation)
      { "dados" => { "id" => 1, "ultimoStatus" => { "nome" => "Ana", "situacao" => situation } } }
    end

    it "notes when the deputy has just left office, once" do
      deputy = create(:deputy, external_id: 1)
      allow(client).to receive(:deputy).and_return(detail("Fim de Mandato"))

      described_class.perform_now(1)
      left_at = deputy.reload.left_at
      described_class.perform_now(1)

      expect(left_at).to be_present
      expect(deputy.reload.left_at).to eq(left_at)
    end

    it "does not for a deputy who stays in office, or one who was not in it" do
      current = create(:deputy, external_id: 1)
      former = create(:deputy, :former, external_id: 2)
      allow(client).to receive(:deputy).with(1).and_return(detail("Exercício"))
      allow(client).to receive(:deputy).with(2)
        .and_return("dados" => { "id" => 2, "ultimoStatus" => { "situacao" => "Licença" } })

      described_class.perform_now(1)
      described_class.perform_now(2)

      expect([ current.reload.left_at, former.reload.left_at ]).to eq([ nil, nil ])
    end
  end
end
