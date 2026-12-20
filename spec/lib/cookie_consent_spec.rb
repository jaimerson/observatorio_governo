require "rails_helper"

RSpec.describe CookieConsent do
  let(:jar) { ActionDispatch::Request.new(Rack::MockRequest.env_for("/")).cookie_jar }
  subject(:consent) { described_class.new(jar) }

  it "is undecided until the visitor chooses, and ignores unknown values" do
    expect(consent).to be_undecided
    jar[:cookie_consent] = "maybe"
    expect(consent).to be_undecided
    expect(consent.status).to be_nil
  end

  it "remembers acceptance and declining" do
    consent.accept!
    expect(consent).to be_accepted

    consent.decline!
    expect(consent).to be_declined
  end

  it "saves the language only after acceptance" do
    consent.remember_locale("en")
    expect(jar[:locale]).to be_nil

    consent.accept!
    consent.remember_locale("en")

    expect(jar[:locale]).to eq("en")
    expect(consent.stored_locale).to eq("en")
  end

  it "does not trust a saved language it doesn't ship, or one without consent" do
    jar[:locale] = "xx"
    consent.accept!
    expect(consent.stored_locale).to be_nil

    jar[:locale] = "en"
    consent.decline!
    expect(consent.stored_locale).to be_nil
  end

  it "deletes the language cookie when declining" do
    consent.accept!
    consent.remember_locale("en")

    consent.decline!

    expect(jar[:locale]).to be_nil
  end
end
