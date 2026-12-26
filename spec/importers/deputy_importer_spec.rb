require "rails_helper"

RSpec.describe DeputyImporter do
  let!(:party) { create(:party, external_id: 37_903, identifier: "PP") }
  let!(:state) { create(:state, external_id: 16, abbreviation: "BA") }
  let!(:legislature) { create(:legislature, external_id: 57) }

  def list_item(overrides = {})
    { "id" => 1, "uri" => "https://x/deputados/1", "nome" => "João Leão", "siglaPartido" => "PP",
      "uriPartido" => "https://dadosabertos.camara.leg.br/api/v2/partidos/37903", "siglaUf" => "BA",
      "idLegislatura" => 57, "urlFoto" => "https://x/1.jpg", "email" => "dep.joaoleao@camara.leg.br" }.merge(overrides)
  end

  describe ".page" do
    it "stores deputies as federal and links party, state and legislature" do
      described_class.page("dados" => [ list_item ])

      deputy = Deputy.find_by!(external_id: 1)
      expect(deputy).to have_attributes(name: "João Leão", kind: "federal", email: "dep.joaoleao@camara.leg.br")
      expect(deputy).to be_kind_federal
      expect([ deputy.party, deputy.state, deputy.legislature ]).to eq([ party, state, legislature ])
    end

    it "stamps listed_at on every run without moving updated_at when nothing else changed" do
      described_class.page("dados" => [ list_item ])
      Deputy.update_all(updated_at: 2.days.ago, listed_at: 2.days.ago)
      before = Deputy.last

      described_class.page("dados" => [ list_item ])

      expect(Deputy.last.updated_at).to eq(before.updated_at)
      expect(Deputy.last.listed_at).to be > before.listed_at
    end

    it "is idempotent and keeps already-fetched details" do
      described_class.page("dados" => [ list_item ])
      Deputy.find_by!(external_id: 1).update!(civil_name: "JOAO LEAO", details_fetched_at: Time.current)

      described_class.page("dados" => [ list_item("nome" => "João Leão Neto") ])

      expect(Deputy.count).to eq(1)
      expect(Deputy.last).to have_attributes(name: "João Leão Neto", civil_name: "JOAO LEAO")
      expect(Deputy.last.details_fetched_at).to be_present
    end

    it "leaves the party blank when it is unknown instead of failing" do
      described_class.page("dados" => [ list_item("uriPartido" => "https://x/partidos/999") ])

      expect(Deputy.last.party).to be_nil
    end
  end

  describe ".detail" do
    let(:body) do
      { "dados" => {
        "id" => 1, "nomeCivil" => "JOAO LEAO", "cpf" => "11122233344", "sexo" => "M",
        "dataNascimento" => "1960-01-02", "dataFalecimento" => nil, "ufNascimento" => "BA",
        "municipioNascimento" => "Salvador", "escolaridade" => "Superior", "urlWebsite" => "https://joao.example",
        "redeSocial" => [ "https://twitter.com/joao" ],
        "ultimoStatus" => {
          "nome" => "João Leão", "nomeEleitoral" => "João Leão", "situacao" => "Exercício",
          "condicaoEleitoral" => "Titular", "email" => nil,
          "gabinete" => { "predio" => "4", "sala" => "639", "andar" => "6", "telefone" => "3215-5639", "email" => "g@camara.leg.br" }
        }
      } }
    end

    it "stores the details (including the CPF) and links the birth state" do
      described_class.page("dados" => [ list_item ])

      described_class.detail(body)

      deputy = Deputy.find_by!(external_id: 1)
      expect(deputy).to have_attributes(
        civil_name: "JOAO LEAO", sex: "M", birth_date: Date.new(1960, 1, 2), birth_city: "Salvador",
        birth_state: state, education: "Superior", situation: "Exercício", electoral_condition: "Titular",
        social_urls: [ "https://twitter.com/joao" ], office_room: "639", office_phone: "3215-5639",
        name: "João Leão"
      )
      expect(deputy.details_fetched_at).to be_present
      expect(deputy.cpf).to eq("11122233344")
    end

    it "keeps only digits of the CPF, and nothing if it isn't 11 of them" do
      expect(DeputyImporter.normalize_cpf("111.222.333-44")).to eq("11122233344")
      expect(DeputyImporter.normalize_cpf("123")).to be_nil
      expect(DeputyImporter.normalize_cpf(nil)).to be_nil
    end

    it "keeps the CPF out of the search index, the page and the model's inspect output" do
      described_class.detail(body)
      deputy = Deputy.find_by!(external_id: 1)

      expect(deputy.search_data.values.map(&:to_s)).not_to include("11122233344")
      expect(deputy.inspect).not_to include("11122233344")
    end

    it "creates the deputy if the list hasn't been imported yet" do
      expect { described_class.detail(body) }.to change(Deputy, :count).by(1)
    end
  end

  describe ".from_party_leader" do
    let(:lider) do
      { "uri" => "https://dadosabertos.camara.leg.br/api/v2/deputados/204450", "nome" => "Doutor Luizinho",
        "uf" => "BA", "idLegislatura" => 57, "urlFoto" => "https://x/204450.jpg" }
    end

    it "creates a placeholder once, then reuses it" do
      first = described_class.from_party_leader(lider, party: party)
      second = described_class.from_party_leader(lider, party: party)

      expect(second).to eq(first)
      expect(first).to have_attributes(external_id: 204_450, name: "Doutor Luizinho", party: party, state: state, legislature: legislature)
    end
  end

  it "drops unsafe URLs from the API when importing details" do
    described_class.detail(
      "dados" => { "id" => 1, "urlWebsite" => "javascript:alert(1)", "redeSocial" => [ "javascript:alert(2)", "https://ok.example" ],
                   "ultimoStatus" => { "nome" => "X" } }
    )

    expect(Deputy.last).to have_attributes(website_url: nil, social_urls: [ "https://ok.example" ])
  end

  it "keeps only http(s) photo URLs from the list and detail endpoints" do
    described_class.page("dados" => [
      { "id" => 1, "nome" => "A", "urlFoto" => "javascript:alert(1)" },
      { "id" => 2, "nome" => "B", "urlFoto" => "https://www.camara.leg.br/b.jpg" }
    ])

    expect(Deputy.order(:external_id).pluck(:photo_url)).to eq([ nil, "https://www.camara.leg.br/b.jpg" ])

    described_class.detail("dados" => { "id" => 1, "ultimoStatus" => { "urlFoto" => "data:image/svg+xml,x" } })
    expect(Deputy.find_by!(external_id: 1).photo_url).to be_nil
  end
end
