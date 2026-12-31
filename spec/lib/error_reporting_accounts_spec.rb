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

  # The statements Rails really runs for follows, as a trace would carry them.
  def traced_sql
    statements = []
    subscriber = ->(*, payload) { statements << payload[:sql] unless payload[:name].in?(%w[SCHEMA TRANSACTION]) }
    ActiveSupport::Notifications.subscribed(subscriber, "sql.active_record") { yield }
    statements
  end

  it "removes who follows whom from every traced statement, keeping its shape" do
    user = User.create!(name: "Maria", email: "maria@example.com", google_uid: "g-1")
    deputy = create(:deputy)
    Deputy.where(id: deputy.id).update_all(id: 987_654)
    User.where(id: user.id).update_all(id: 876_543)
    user = User.find(876_543)
    deputy = Deputy.find(987_654)

    spans = traced_sql do
      Follow.add(user, deputy)
      Follow.where(user_id: user.id, **Follow.key(deputy)).exists?
      DeputyPageQuery.call(deputy.id, user_id: user.id)
      user.follows.to_a
      FeedViewModel.new(user, aba: "seguindo").entries
      Follow.remove(user, deputy)
    end.map { |sql| { op: "db.sql.active_record", description: sql.dup } }
    expect(spans.map { |span| span[:description] }.join).to include("876543", "987654")

    described_class.scrub(Struct.new(:spans).new(spans))

    text = spans.map { |span| span[:description] }.join("\n")
    expect(text).not_to include("876543", "987654")
    expect(text).to include(%(INSERT INTO "follows"), "FROM follows f WHERE f.user_id = ? AND f.deputy_id = d.id",
                            "LIMIT ?")
  end

  it "removes the values of a failed follow from the exception message" do
    error = ActiveRecord::StatementInvalid.new(
      %(PG::UniqueViolation: Key (user_id, deputy_id)=(876543, 987654) exists: INSERT INTO "follows" VALUES (876543))
    )
    event = Sentry::ErrorEvent.new(configuration: Sentry::Configuration.new)
    event.add_exception_interface(error, mechanism: Sentry::Mechanism.new)

    value = described_class.scrub(event).exception.values.sole.value

    expect(value).not_to include("876543", "987654")
  end

  it "leaves names with digits and placeholders alone, and records no SQL breadcrumbs" do
    span = { op: "db.sql.active_record", description: "SELECT t1.a::int8 FROM t1 WHERE b = $1 AND c = -2.5" }

    described_class.scrub(Struct.new(:spans).new([ span ]))

    expect(span[:description]).to eq("SELECT t1.a::int8 FROM t1 WHERE b = $1 AND c = ?")
    expect(Sentry.configuration&.breadcrumbs_logger.to_a).to be_empty
  end
end
