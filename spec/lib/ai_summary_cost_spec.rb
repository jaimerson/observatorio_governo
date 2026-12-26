require "rails_helper"

RSpec.describe AiSummaryCost do
  it "prices a call by its input and output tokens" do
    expect(described_class.usd(model: "claude-haiku-5-5", input_tokens: 4_000, output_tokens: 1_000))
      .to be_within(1e-9).of(0.0009)
    expect(described_class.usd(model: "other", input_tokens: 1, output_tokens: 1)).to be_nil
  end

  it "projects a month in which every deputy changes every day" do
    expect(described_class.monthly_ceiling([ 0.0008, 0.0010 ], deputies: 513)).to be_within(0.01).of(13.85)
  end
end
