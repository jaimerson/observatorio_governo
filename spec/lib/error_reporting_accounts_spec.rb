require "rails_helper"

RSpec.describe ErrorReporting, "and accounts" do
  it "keeps names, codes, addresses and tokens out of logs and #inspect" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    filtered = filter.filter("code" => "google-code", "email" => "a@b.c", "token" => "x")

    expect(filtered.values.uniq).to eq([ "[FILTERED]" ])
    expect(User.new(name: "Maria", email: "maria@example.com", google_uid: "g-1").inspect)
      .not_to include("Maria", "maria@", "g-1")
  end

  it "removes the request body, cookies and user from events" do
    event = Sentry::Event.new(configuration: Sentry::Configuration.new)
    event.rack_env = { "REQUEST_METHOD" => "POST", "rack.input" => StringIO.new("email=a@b.c"),
                       "HTTP_COOKIE" => "login=x", "HTTP_REFERER" => "https://example.com/?q=maria" }
    event.user = { email: "a@b.c" }

    scrubbed = described_class.scrub(event)

    expect([ scrubbed.request.data, scrubbed.request.cookies, scrubbed.user ]).to eq([ nil, nil, {} ])
    expect(scrubbed.request.headers.keys).not_to include("Cookie", "Referer")
  end

  it "removes the values written into traced SQL" do
    span = { op: "db.sql.active_record",
             description: %(INSERT INTO "users" ("name", "email") VALUES ('Maria D''Ávila', 'maria@example.com')) }
    event = Struct.new(:spans).new([ span ])

    described_class.scrub(event)

    expect(span[:description]).to eq(%(INSERT INTO "users" ("name", "email") VALUES (?, ?)))
  end

  it "removes addresses, and a users query's values, from exception messages" do
    error = ActiveRecord::StatementInvalid.new(
      %(PG: Key (email)=(maria@example.com) failed: SELECT * FROM "users" WHERE "users"."google_uid" = 'g-1')
    )
    event = Sentry::ErrorEvent.new(configuration: Sentry::Configuration.new)
    event.add_exception_interface(error, mechanism: Sentry::Mechanism.new)

    value = described_class.scrub(event).exception.values.sole.value

    expect(value).not_to include("maria@example.com", "g-1")
  end
end
