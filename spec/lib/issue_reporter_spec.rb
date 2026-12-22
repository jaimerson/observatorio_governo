require "rails_helper"

RSpec.describe IssueReporter do
  before do
    allow(Rails.logger).to receive(:warn)
    allow(Rails.logger).to receive(:error)
    allow(Sentry).to receive(:capture_message)
  end

  it "logs a warning and reports it to Sentry as a warning" do
    described_class.warn("slow", fingerprint: "slow-thing", count: 3)

    expect(Rails.logger).to have_received(:warn).with("slow")
    expect(Sentry).to have_received(:capture_message)
      .with("slow", level: :warning, extra: { count: 3 }, fingerprint: [ "slow-thing" ])
  end

  it "logs an error and reports it to Sentry as an error" do
    described_class.error("broken")

    expect(Rails.logger).to have_received(:error).with("broken")
    expect(Sentry).to have_received(:capture_message).with("broken", level: :error, extra: {})
  end

  it "never raises if Sentry does" do
    allow(Sentry).to receive(:capture_message).and_raise("down")

    expect { described_class.error("broken") }.not_to raise_error
  end
end
