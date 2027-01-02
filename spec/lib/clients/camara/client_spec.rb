require "rails_helper"

RSpec.describe Camara::Client do
  let(:throttle) { instance_double(Camara::Throttle, reserve: [ 0, true ]) }
  let(:breaker) { instance_double(Camara::CircuitBreaker, allow!: nil, success: nil, failure: 0) }
  let(:client) { described_class.new(throttle: throttle, breaker: breaker, base_url: "https://api.test/v2") }
  let(:body) { { dados: [ { id: 1, sigla: "AAA", nome: "Aaa", uri: "u" } ], links: [] } }

  it "GETs /partidos as JSON with pagination params" do
    stub = stub_request(:get, "https://api.test/v2/partidos")
      .with(query: { pagina: 2, itens: 100, ordenarPor: "id" }, headers: { "Accept" => "application/json" })
      .to_return(status: 200, body: body.to_json)

    expect(client.parties(page: 2)["dados"].first["sigla"]).to eq("AAA")
    expect(stub).to have_been_requested
  end

  it "asks for every party since a date with both ends of the range" do
    today = Date.current.iso8601
    stub = stub_request(:get, "https://api.test/v2/partidos")
      .with(query: { pagina: 1, itens: 100, ordenarPor: "id", dataInicio: "1826-01-01", dataFim: today })
      .to_return(status: 200, body: body.to_json)

    client.parties(since: Party::EARLIEST_DATE)

    expect(stub).to have_been_requested
  end

  it "raises Throttled without calling the API when out of budget" do
    allow(throttle).to receive(:reserve).and_return([ 1.5, true ])

    expect { client.parties }.to raise_error(Camara::Throttled) { |e| expect(e.retry_after).to eq(1.5) }
    expect(a_request(:any, /api.test/)).not_to have_been_made
  end

  it "keeps the place in line it was given: its next request goes straight out" do
    allow(throttle).to receive(:reserve).and_return([ 1.5, true ])
    expect { client.parties }.to raise_error(Camara::Throttled) { |e| expect(e).to be_reserved }

    stub_request(:get, /partidos/).to_return(body: { dados: [] }.to_json)
    allow(throttle).to receive(:reserve).and_raise("must not ask again")
    expect { client.parties }.not_to raise_error
  end

  it "is not given a place when the line is too long, and asks again next time" do
    allow(throttle).to receive(:reserve).and_return([ 300.0, false ])
    expect { client.parties }.to raise_error(Camara::Throttled) { |e| expect(e).not_to be_reserved }
    expect { client.parties }.to raise_error(Camara::Throttled)
  end

  it "can start out with a reserved slot (a job that was told to come back at its turn)" do
    stub_request(:get, /partidos/).to_return(body: { dados: [] }.to_json)
    allow(throttle).to receive(:reserve).and_raise("must not ask")

    expect { described_class.new(throttle: throttle, reserved: true).parties }.not_to raise_error
  end

  it "asks for a deputy's expenses of an older legislature by its id (without it the API answers empty)" do
    stub = stub_request(:get, %r{/deputados/1/despesas}).with(query: hash_including("idLegislatura" => "56", "ano" => "2022", "mes" => "3"))
                                                           .to_return(body: { dados: [] }.to_json)
    client.deputy_expenses(1, year: 2022, month: 3, legislature: 56)
    expect(stub).to have_been_requested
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

  describe "votings" do
    it "treats a 404 on the votes as nobody having voted by name, and does not trip the breaker" do
      stub_request(:get, "https://api.test/v2/votacoes/1-2/votos").to_return(status: 404)

      expect(client.voting_votes("1-2")).to eq("dados" => [])
    end

    it "treats a 404 on a party's members as an empty list: the API lists parties it has no record of" do
      stub_request(:get, "https://api.test/v2/partidos/37999/membros")
        .with(query: hash_including("idLegislatura" => "56")).to_return(status: 404)

      expect(client.party_members(37999, legislature: 56)).to eq("dados" => [])
    end

    it "refuses an id that is not the API's shape" do
      expect { client.voting("../deputados") }.to raise_error(ArgumentError)
    end

    it "asks for a date range, newest first" do
      stub = stub_request(:get, "https://api.test/v2/votacoes")
             .with(query: hash_including("dataInicio" => "2026-03-01", "dataFim" => "2026-03-31", "ordem" => "DESC"))
             .to_return(body: { dados: [] }.to_json)

      client.votings(from: Date.new(2026, 3, 1), to: Date.new(2026, 3, 31))

      expect(stub).to have_been_requested
    end
  end

  describe "circuit breaker" do
    it "does not call the API while the circuit is open" do
      allow(breaker).to receive(:allow!).and_raise(Camara::CircuitOpen.new(12))

      expect { client.parties }.to raise_error(Camara::CircuitOpen) { |e| expect(e.retry_after).to eq(12) }
      expect(a_request(:any, /api.test/)).not_to have_been_made
    end

    it "is not consulted when the throttle has no budget" do
      allow(throttle).to receive(:reserve).and_return([ 1.0, true ])

      expect { client.parties }.to raise_error(Camara::Throttled)
      expect(breaker).not_to have_received(:allow!)
    end

    it "records a success for a 2xx" do
      stub_request(:get, /api.test/).to_return(status: 200, body: body.to_json)

      client.parties

      expect(breaker).to have_received(:success)
      expect(breaker).not_to have_received(:failure)
    end

    it "records a failure for a 5xx" do
      stub_request(:get, /api.test/).to_return(status: 500)

      expect { client.parties }.to raise_error(Camara::Error)

      expect(breaker).to have_received(:failure).with(reason: "HTTP 500")
    end

    it "records a failure for a 429, passing on Retry-After" do
      stub_request(:get, /api.test/).to_return(status: 429, headers: { "Retry-After" => "7" })

      expect { client.parties }.to raise_error(Camara::Throttled)

      expect(breaker).to have_received(:failure).with(reason: "HTTP 429", retry_after: 7.0)
    end

    it "records a failure for a timeout or a refused connection" do
      stub_request(:get, /api.test/).to_timeout
      expect { client.parties }.to raise_error(Camara::Error)
      expect(breaker).to have_received(:failure).with(reason: /Timeout/)

      stub_request(:get, /api.test/).to_raise(Errno::ECONNREFUSED)
      expect { client.parties }.to raise_error(Camara::Error)
      expect(breaker).to have_received(:failure).with(reason: "Errno::ECONNREFUSED")
    end

    it "treats other client errors as the API being up (our request's fault, not an outage)" do
      stub_request(:get, /api.test/).to_return(status: 404)

      expect { client.parties }.to raise_error(Camara::Error, /404/)

      expect(breaker).to have_received(:success)
      expect(breaker).not_to have_received(:failure)
    end

    # Real breaker on the real Redis, tiny delays: the whole open -> probe -> closed cycle.
    context "end to end" do
      let(:redis) { Camara::Throttle.default_redis }
      let(:key) { "camara:breaker:test:#{SecureRandom.hex(4)}" }
      let(:breaker) { Camara::CircuitBreaker.new(base_delay: 0.1, max_delay: 0.2, alert_after: 99, key: key, redis: redis) }

      after { redis.del(key) }

      it "stops calling the API after a 503, probes after the backoff, and resumes once a probe succeeds" do
        stub_request(:get, /api.test/).to_return(status: 503).then.to_return(status: 503).then
          .to_return(status: 200, body: body.to_json)

        expect { client.parties }.to raise_error(Camara::Error, /503/)
        expect { client.parties }.to raise_error(Camara::CircuitOpen)
        expect(a_request(:get, /api.test/)).to have_been_made.once # the second call never left

        sleep 0.15
        expect { client.parties }.to raise_error(Camara::Error, /503/) # the probe fails: longer cooldown
        expect { client.parties }.to raise_error(Camara::CircuitOpen)

        sleep 0.25
        expect(client.parties["dados"]).to be_present # the probe succeeds: closed again
        expect(client.parties["dados"]).to be_present # and requests flow normally
        expect(a_request(:get, /api.test/)).to have_been_made.times(4)
      end
    end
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
