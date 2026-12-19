require "rails_helper"

RSpec.describe Party do
  it "has a valid factory" do
    expect(build(:party)).to be_valid
  end

  it "requires a unique external_id" do
    create(:party, external_id: 1)
    expect(build(:party, external_id: 1)).not_to be_valid
  end

  it "requires identifier and name" do
    expect(build(:party, identifier: nil, name: nil)).not_to be_valid
  end
end
