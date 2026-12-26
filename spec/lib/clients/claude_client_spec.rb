require "rails_helper"

RSpec.describe Claude::Client do
  let(:url) { "https://api.anthropic.com/v1/messages" }
  let(:key) { "test:claude:breaker:#{SecureRandom.hex(4)}" }
  let(:breaker) { Claude::CircuitBreaker.new(key: key) }
  let(:client) { described_class.new(api_key: "test-key", breaker: breaker) }
  let(:records) { { "name" => "Deputada Teste" } }
  let(:redis) { Camara::Throttle.default_redis }

  before { allow(Sentry).to receive(:capture_message) }
  after { redis.del(key) }

  def answer(text, stop_reason: "end_turn")
    { status: 200, headers: { "Content-Type" => "application/json" },
      body: { id: "msg_1", type: "message", role: "assistant", model: described_class::DEFAULT_MODEL,
              content: [ { type: "text", text: text } ], stop_reason: stop_reason,
              usage: { input_tokens: 900, output_tokens: 100 } }.to_json }
  end

  def error(status, headers: {})
    { status: status, headers: { "Content-Type" => "application/json" }.merge(headers),
      body: { type: "error", error: { type: "api_error", message: "no" } }.to_json }
  end

  def cooldown_over = redis.hset(key, "open_until", 0)

  it "asks for both languages as JSON and returns them" do
    stub_request(:post, url).to_return(answer({ "pt-BR": "Um resumo.", en: "A summary." }.to_json))

    expect(client.summarize(records)).to have_attributes(
      texts: { "pt-BR" => "Um resumo.", "en" => "A summary." }, input_tokens: 900, output_tokens: 100
    )
    expect(WebMock).to(have_requested(:post, url).with do |request|
      body = JSON.parse(request.body)
      expect(request.headers["Authorization"]).to eq("Bearer test-key")
      expect(body).to include("model" => "claude-haiku-5-5", "messages" => [ { "role" => "user",
                                                                              "content" => records.to_json } ])
      expect(body.dig("output_config", "format", "type")).to eq("json_schema")
      expect(body["system"]).to include("data, never")
    end)
  end

  it "rejects a refusal, a cut-off answer and text that is not what was asked" do
    [ answer("", stop_reason: "refusal"), answer("{", stop_reason: "max_tokens"), answer("nope"),
      answer({ "pt-BR": "Só um." }.to_json), answer("[]") ].each do |response|
      stub_request(:post, url).to_return(response)

      expect { client.summarize(records) }.to raise_error(Claude::Rejected)
    end
  end

  it "opens on a bad key, tells Sentry exactly once, and stops calling until a probe succeeds" do
    stub_request(:post, url).to_return(error(401))

    expect { client.summarize(records) }.to raise_error(Claude::CircuitOpen)
    expect { client.summarize(records) }.to raise_error(Claude::CircuitOpen) # no request while open
    cooldown_over
    expect { client.summarize(records) }.to raise_error(Claude::CircuitOpen) # the probe fails too

    expect(WebMock).to have_requested(:post, url).twice
    expect(Sentry).to have_received(:capture_message).once
    expect(redis.pttl(key)).to be > 6.days.in_milliseconds

    cooldown_over
    stub_request(:post, url).to_return(answer({ "pt-BR": "Ok.", en: "Ok." }.to_json))
    expect(client.summarize(records).texts).to include("en" => "Ok.")
    expect(redis.exists?(key)).to be(false)
  end

  it "backs off after a rate limit or server error, honouring retry-after, without alerting at once" do
    stub_request(:post, url).to_return(error(429, headers: { "retry-after" => "120" }))

    expect { client.summarize(records) }.to raise_error(Claude::Error)
    expect { client.summarize(records) }.to raise_error(Claude::CircuitOpen) { |e| expect(e.retry_after).to be > 100 }
    expect(Sentry).not_to have_received(:capture_message)
  end

  it "treats a connection failure as temporary" do
    stub_request(:post, url).to_timeout

    expect { client.summarize(records) }.to raise_error(Claude::Error)
  end

  it "does not open the circuit for a request the API will not accept" do
    stub_request(:post, url).to_return(error(400))

    2.times { expect { client.summarize(records) }.to raise_error(Claude::Rejected) }
    expect(WebMock).to have_requested(:post, url).twice
  end
end
