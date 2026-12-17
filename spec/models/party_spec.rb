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

  describe ".attributes_from_api" do
    it "maps the API's Portuguese keys" do
      item = { "id" => 36899, "sigla" => "MDB", "nome" => "Movimento Democrático Brasileiro", "uri" => "https://x/36899" }
      expect(described_class.attributes_from_api(item)).to eq(
        external_id: 36899, identifier: "MDB", name: "Movimento Democrático Brasileiro", uri: "https://x/36899"
      )
    end
  end

  describe "#import_detail" do
    let(:party) { create(:party) }
    let(:body) do
      { "dados" => { "status" => { "lider" => {
        "uri" => "https://dadosabertos.camara.leg.br/api/v2/deputados/204450", "nome" => "Doutor Luizinho", "uf" => "RJ", "idLegislatura" => 57
      } } } }
    end

    it "sets the leader, creating a placeholder deputy if needed" do
      party.import_detail(body)

      expect(party.reload.leader).to have_attributes(external_id: 204_450, name: "Doutor Luizinho", party: party)
    end

    it "points at an existing deputy instead of duplicating it" do
      deputy = create(:deputy, external_id: 204_450)

      expect { party.import_detail(body) }.not_to change(Deputy, :count)
      expect(party.reload.leader).to eq(deputy)
    end

    it "clears the leader when the API reports none" do
      party.update!(leader: create(:deputy))

      party.import_detail("dados" => { "status" => {} })

      expect(party.reload.leader).to be_nil
    end
  end
end
