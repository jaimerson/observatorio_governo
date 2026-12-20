require "rails_helper"

RSpec.describe ErrorReporting do
  def event_for(url, query)
    Sentry::ErrorEvent.new(configuration: Sentry.configuration).tap do |event|
      event.rack_env = Rack::MockRequest.env_for("#{url}?#{query}", "REMOTE_ADDR" => "203.0.113.5", "HTTP_COOKIE" => "cookie_consent=accepted")
    end
  end

  it "removes search terms from the request URL and query string" do
    event = described_class.scrub(event_for("http://example.org/deputados", "q=maria+silva&uf=SP"))

    expect(event.request.url).to eq("http://example.org/deputados")
    expect(event.request.query_string).to be_nil
    expect(event.to_h.to_s).not_to include("maria")
  end

  it "copes with events that have no request" do
    event = Sentry::ErrorEvent.new(configuration: Sentry.configuration)
    expect(described_class.scrub(event)).to equal(event)
  end

  it "is a no-op SDK in test: no DSN, nothing is sent" do
    expect(Sentry.configuration.dsn).to be_nil
    expect(Sentry.configuration.send_default_pii).to be(false)
  end
end
