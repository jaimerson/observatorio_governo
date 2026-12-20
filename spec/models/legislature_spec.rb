require "rails_helper"

RSpec.describe Legislature do
  it "requires a unique external_id and its dates" do
    create(:legislature, external_id: 57)

    expect(build(:legislature, external_id: 57)).not_to be_valid
    expect(build(:legislature, starts_on: nil)).not_to be_valid
  end

  it "lists the latest first" do
    old = create(:legislature, external_id: 56)
    recent = create(:legislature, external_id: 57)

    expect(described_class.latest_first).to eq([ recent, old ])
  end
end
