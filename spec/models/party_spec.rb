require "rails_helper"

RSpec.describe Party do
  it "has a valid factory" do
    expect(build(:party)).to be_valid
  end

  it "requires a unique camara_id" do
    create(:party, camara_id: 1)
    expect(build(:party, camara_id: 1)).not_to be_valid
  end

  it "requires acronym and name" do
    expect(build(:party, acronym: nil, name: nil)).not_to be_valid
  end

  describe ".attributes_from_api" do
    it "maps the API's Portuguese keys" do
      item = { "id" => 36899, "sigla" => "MDB", "nome" => "Movimento Democrático Brasileiro", "uri" => "https://x/36899" }
      expect(described_class.attributes_from_api(item)).to eq(
        camara_id: 36899, acronym: "MDB", name: "Movimento Democrático Brasileiro", uri: "https://x/36899"
      )
    end
  end
end
