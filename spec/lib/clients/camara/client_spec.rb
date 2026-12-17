require "rails_helper"

RSpec.describe Camara::Client do
  let(:throttle) { instance_double(Camara::Throttle, acquire: 0) }
  let(:client) { described_class.new(throttle: throttle, base_url: "https://api.test/v2") }
  let(:body) { { dados: [ { id: 1, sigla: "AAA", nome: "Aaa", uri: "u" } ], links: [] } }

  it "GETs /partidos as JSON with pagination params" do
    stub = stub_request(:get, "https://api.test/v2/partidos")
      .with(query: { pagina: 2, itens: 100, ordenarPor: "id" }, headers: { "Accept" => "application/json" })
      .to_return(status: 200, body: body.to_json)

    expect(client.parties(page: 2)["dados"].first["sigla"]).to eq("AAA")
    expect(stub).to have_been_requested
  end

  it "raises Throttled without calling the API when out of budget" do
    allow(throttle).to receive(:acquire).and_return(1.5)

    expect { client.parties }.to raise_error(Camara::Throttled) { |e| expect(e.retry_after).to eq(1.5) }
    expect(a_request(:any, /api.test/)).not_to have_been_made
  end

  it "turns a 429 into Throttled, honouring Retry-After" do
    stub_request(:get, /api.test/).to_return(status: 429, headers: { "Retry-After" => "7" })

    expect { client.parties }.to raise_error(Camara::Throttled) { |e| expect(e.retry_after).to eq(7.0) }
  end

  it "raises Camara::Error on 5xx, timeouts and bad JSON" do
    stub_request(:get, /api.test/).to_return(status: 503)
    expect { client.parties }.to raise_error(Camara::Error, /503/)

    stub_request(:get, /api.test/).to_timeout
    expect { client.parties }.to raise_error(Camara::Error)

    stub_request(:get, /api.test/).to_return(status: 200, body: "<html>")
    expect { client.parties }.to raise_error(Camara::Error, /Invalid JSON/)
  end

  describe ".next_page?" do
    it "detects a rel=next link" do
      expect(described_class.next_page?("links" => [ { "rel" => "next" } ])).to be(true)
      expect(described_class.next_page?("links" => [ { "rel" => "self" } ])).to be(false)
      expect(described_class.next_page?({})).to be(false)
    end
  end

  describe "endpoints" do
    it "maps methods to the documented paths" do
      %w[/referencias/uf /legislaturas /partidos/5 /deputados /deputados/9].each do |path|
        stub_request(:get, %r{\Ahttps://api.test/v2#{path}(\?|\z)}).to_return(status: 200, body: { dados: [] }.to_json)
      end

      client.states
      client.legislatures
      client.party(5)
      client.deputies(page: 3)
      client.deputy(9)

      expect(a_request(:get, "https://api.test/v2/deputados").with(query: hash_including("pagina" => "3", "itens" => "100"))).to have_been_made
    end

    it "refuses non-numeric ids instead of building odd URLs" do
      expect { client.deputy("1/../../x") }.to raise_error(ArgumentError)
    end
  end

  describe ".id_from_uri" do
    it "extracts the trailing id" do
      expect(described_class.id_from_uri("https://dadosabertos.camara.leg.br/api/v2/partidos/36899")).to eq(36_899)
      expect(described_class.id_from_uri(nil)).to be_nil
      expect(described_class.id_from_uri("https://x/partidos")).to be_nil
    end
  end
end
