require "rails_helper"

RSpec.describe News::Client do
  subject(:client) { described_class.new(throttle: throttle, breaker: breaker) }

  let(:throttle) { instance_double(Camara::Throttle, acquire: 0) }
  let(:breaker) { instance_double(Camara::CircuitBreaker, allow!: nil, success: nil, failure: 0) }
  let(:url) { "https://example.com/feed" }

  it "returns the body and the validators" do
    stub_request(:get, url).with(headers: { "User-Agent" => described_class::USER_AGENT })
                           .to_return(body: "<rss/>", headers: { "ETag" => '"v1"', "Last-Modified" => "yesterday" })

    expect(client.get(url)).to have_attributes(body: "<rss/>", etag: '"v1"', last_modified: "yesterday",
                                               not_modified?: false)
    expect(breaker).to have_received(:success)
  end

  it "asks conditionally and keeps the validators on 304" do
    stub_request(:get, url).with(headers: { "If-None-Match" => '"v1"', "If-Modified-Since" => "yesterday" })
                           .to_return(status: 304)

    expect(client.get(url, etag: '"v1"', last_modified: "yesterday"))
      .to have_attributes(not_modified?: true, etag: '"v1"', last_modified: "yesterday")
  end

  it "follows a redirect within the host, but not to another one or to http" do
    stub_request(:get, url).to_return(status: 301, headers: { "Location" => "/novo" })
    stub_request(:get, "https://example.com/novo").to_return(body: "<rss/>")
    expect(client.get(url).body).to eq("<rss/>")

    [ "https://other.example.org/feed", "http://example.com/feed", "https://169.254.169.254/" ].each do |target|
      stub_request(:get, url).to_return(status: 302, headers: { "Location" => target })
      expect { client.get(url) }.to raise_error(News::Error)
    end
  end

  it "refuses a response that is too big" do
    stub_request(:get, url).to_return(body: "a" * (described_class::MAX_BYTES + 1))

    expect { client.get(url) }.to raise_error(News::Error, /over/)
  end

  it "does not call the host while throttled or backing off" do
    allow(throttle).to receive(:acquire).and_return(2.0)
    expect { client.get(url) }.to raise_error(News::Throttled)

    allow(throttle).to receive(:acquire).and_return(0)
    allow(breaker).to receive(:allow!).and_raise(Camara::CircuitOpen.new(60))
    expect { client.get(url) }.to raise_error(News::Throttled)
    expect(a_request(:get, url)).not_to have_been_made
  end

  it "counts 429, 5xx and network failures against the host, but not a 404" do
    stub_request(:get, url).to_return(status: 429, headers: { "Retry-After" => "120" })
    expect { client.get(url) }.to raise_error(News::Throttled) { |e| expect(e.retry_after).to eq(120) }

    stub_request(:get, url).to_return(status: 503)
    expect { client.get(url) }.to raise_error(News::Error, "HTTP 503")

    stub_request(:get, url).to_timeout
    expect { client.get(url) }.to raise_error(News::Error)
    expect(breaker).to have_received(:failure).exactly(3).times

    stub_request(:get, url).to_return(status: 404)
    expect { client.get(url) }.to raise_error(News::Error, "HTTP 404")
    expect(breaker).to have_received(:failure).exactly(3).times
  end

  it "keeps a throttle and a breaker of its own for each host" do
    keys = %w[a.example.com b.example.com].flat_map do |host|
      [ described_class.throttle_for(host), described_class.breaker_for(host) ].map { _1.instance_variable_get(:@key) }
    end

    expect(keys.uniq.size).to eq(4)
    expect(keys).to all(start_with("news:"))
  end
end
