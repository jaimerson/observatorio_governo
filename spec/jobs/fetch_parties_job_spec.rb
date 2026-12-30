require "rails_helper"

RSpec.describe FetchPartiesJob do
  include ActiveJob::TestHelper

  let(:client) { instance_double(Camara::Client) }

  before { allow(Camara::Client).to receive(:new).and_return(client) }

  def page(items, next_link: false)
    { "dados" => items, "links" => next_link ? [ { "rel" => "next", "href" => "x" } ] : [ { "rel" => "self", "href" => "x" } ] }
  end

  def item(id, sigla)
    { "id" => id, "sigla" => sigla, "nome" => "Partido #{sigla}", "uri" => "https://x/#{id}" }
  end

  it "stores parties and is idempotent" do
    allow(client).to receive(:parties).with(page: 1).and_return(page([ item(1, "AAA"), item(2, "BBB") ]))

    2.times { described_class.perform_now }

    expect(Party.pluck(:identifier)).to contain_exactly("AAA", "BBB")
  end

  it "updates existing parties" do
    create(:party, external_id: 1, identifier: "OLD", name: "Old")
    allow(client).to receive(:parties).and_return(page([ item(1, "NEW") ]))

    described_class.perform_now

    expect(Party.find_by!(external_id: 1).identifier).to eq("NEW")
  end

  it "enqueues the next page when the API links to one" do
    allow(client).to receive(:parties).and_return(page([ item(1, "AAA") ], next_link: true))

    expect { described_class.perform_now }.to have_enqueued_job(described_class).with(2)
  end

  it "re-enqueues itself with a delay when throttled, without raising" do
    allow(client).to receive(:parties).and_raise(Camara::Throttled.new(2.0))

    expect { described_class.perform_now }.to have_enqueued_job(described_class).at(a_value_between(2.seconds.from_now - 1, 4.seconds.from_now))
    expect(Party.count).to eq(0)
  end

  it "waits out an open circuit breaker, without raising or using up retry attempts" do
    allow(client).to receive(:parties).and_raise(Camara::CircuitOpen.new(120.0))

    expect { described_class.perform_now }.to have_enqueued_job(described_class).at(a_value_between(120.seconds.from_now - 1, 123.seconds.from_now))
    expect(Party.count).to eq(0)
  end

  it "hands over to the deputies fetch after the last page" do
    allow(client).to receive(:parties).and_return(page([ item(1, "AAA") ]))

    expect { described_class.perform_now }.to have_enqueued_job(FetchPastPartiesJob)
  end

  it "does not hand over while more pages remain" do
    allow(client).to receive(:parties).and_return(page([ item(1, "AAA") ], next_link: true))

    expect { described_class.perform_now }.not_to have_enqueued_job(FetchPastPartiesJob)
  end

  describe "seats" do
    it "unseats, and drops the leader of, a party gone from the current list" do
      gone = create(:party, external_id: 9, leader: create(:deputy))
      allow(client).to receive(:parties).and_return(page([ item(1, "AAA") ]))

      described_class.perform_now

      expect(gone.reload).to have_attributes(seated: false, leader: nil)
      expect(Party.find_by!(external_id: 1)).to be_seated
    end

    it "unseats nobody when the list comes in several pages, or empty" do
      party = create(:party, external_id: 9)
      allow(client).to receive(:parties).and_return(page([ item(1, "AAA") ], next_link: true))
      described_class.perform_now
      allow(client).to receive(:parties).and_return(page([]))
      described_class.perform_now

      expect(party.reload).to be_seated
    end

    it "adds the parties of the past as unseated, leaving the seated ones so, and carries on to the deputies" do
      current = create(:party, external_id: 1)
      allow(client).to receive(:parties).with(page: 1, since: Party::EARLIEST_DATE)
                                        .and_return(page([ item(1, "AAA"), item(2, "PFL") ]))

      expect { FetchPastPartiesJob.perform_now }.to have_enqueued_job(FetchDeputiesJob)

      expect(current.reload).to be_seated
      expect(Party.find_by!(external_id: 2)).not_to be_seated
    end

    it "takes no leader from a party without a seat" do
      party = create(:party, seated: false)

      PartyImporter.detail(party, { "dados" => { "status" => { "lider" => { "nome" => "Ex Líder" } } } })

      expect(party.reload.leader).to be_nil
      expect(Deputy.count).to eq(0)
    end

    it "offers past parties in the deputies filter only when somebody belongs to them" do
      create(:party, identifier: "VAZIO", seated: false)
      used = create(:party, identifier: "PFL", seated: false)
      create(:deputy, :former, party: used)

      expect(DeputiesIndex.new({}).parties.map(&:identifier)).to include("PFL")
      expect(DeputiesIndex.new({}).parties.map(&:identifier)).not_to include("VAZIO")
    end
  end
end
