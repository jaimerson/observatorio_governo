require "rails_helper"

RSpec.describe AuthSettings do
  it "sends mail from noreply@ the first of APP_HOST's hosts" do
    stub_const("ENV", ENV.to_hash.merge("APP_HOST" => "first.example.org, second.example.org"))

    expect(described_class.mail_host).to eq("first.example.org")
    expect(LoginMailer.no_account("a@example.com").from).to eq([ "noreply@first.example.org" ])
  end

  it "keeps names, codes and addresses out of logs and Sentry" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    filtered = filter.filter("full_name" => "Maria", "code" => "123456", "email" => "a@b.c", "token" => "x")
    expect(filtered.values.uniq).to eq([ "[FILTERED]" ])
    expect(User.new(name: "Maria", google_uid: "g-1").inspect).not_to include("Maria", "g-1")
    expect(ActionMailer::Base.logger).to be_nil

    event = Sentry::Event.new(configuration: Sentry::Configuration.new)
    event.rack_env = { "REQUEST_METHOD" => "POST", "rack.input" => StringIO.new("email=a@b.c"), "HTTP_COOKIE" => "login=x" }
    event.user = { email: "a@b.c" }
    scrubbed = ErrorReporting.scrub(event)
    expect([ scrubbed.request.data, scrubbed.request.cookies, scrubbed.user ]).to eq([ nil, nil, {} ])
  end
end
