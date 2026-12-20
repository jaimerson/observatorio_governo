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

    expect { described_class.perform_now }.to have_enqueued_job(FetchDeputiesJob)
  end

  it "does not hand over while more pages remain" do
    allow(client).to receive(:parties).and_return(page([ item(1, "AAA") ], next_link: true))

    expect { described_class.perform_now }.not_to have_enqueued_job(FetchDeputiesJob)
  end
end
