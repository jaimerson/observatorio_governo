require "rails_helper"

RSpec.describe AuthSettings do
  it "offers Google only when both the client id and secret are set, and never in development" do
    stub_const("ENV", ENV.to_hash.merge("GOOGLE_CLIENT_ID" => "id", "GOOGLE_CLIENT_SECRET" => ""))
    expect(described_class.google?).to be(false)

    stub_const("ENV", ENV.to_hash.merge("GOOGLE_CLIENT_ID" => "id", "GOOGLE_CLIENT_SECRET" => "secret"))
    expect(described_class.google?).to be(true)

    allow(Rails).to receive(:env).and_return(ActiveSupport::StringInquirer.new("development"))
    expect(described_class.google?).to be(false)
  end
end
