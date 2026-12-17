require "rails_helper"

RSpec.describe "Deputies", type: :request do
  let(:party) { create(:party, identifier: "PT", name: "Partido dos Trabalhadores") }
  let(:state) { create(:state, abbreviation: "SP", name: "São Paulo") }

  describe "GET /deputados/:id" do
    it "never renders the CPF, in the page or the suggestions" do
      deputy = create(:deputy, :with_details, name: "Maria Silva", cpf: "11122233344")

      get deputy_path(deputy)
      page = response.body
      get suggestions_deputies_path(q: "Maria")

      expect(response.body).to include("Maria Silva")
      expect(page + response.body).not_to match(/11122233344|111\.222\.333-44/)
    end

    it "shows the data we have, in Portuguese, with placeholders for upcoming stats" do
      legislature = create(:legislature, external_id: 57)
      deputy = create(:deputy, :with_details, name: "Maria Silva", party: party, state: state, legislature: legislature)
      party.update!(leader: deputy)

      get deputy_path(deputy)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('lang="pt-BR"', "Maria Silva", "Deputado Federal", "Líder do PT",
                                       "São Paulo", "DEPUTADO CIVIL", "Feminino", "Recife", "57ª legislatura",
                                       "Anos de mandato", "Projetos aprovados", "Votações",
                                       "(61) 3215-5639", 'href="tel:+556132155639"')
      expect(response.body.scan("Em breve").size).to eq(5)
    end

    it "does not invent numbers for the placeholder statistics" do
      deputy = create(:deputy, :with_details)

      get deputy_path(deputy)

      expect(response.body).not_to match(/R\$\s?\d/)
    end

    it "warns when the details have not been fetched yet" do
      get deputy_path(create(:deputy))

      expect(response.body).to include("ainda estão sendo carregados")
    end

    it "only links http(s) URLs coming from the API" do
      deputy = create(:deputy, :with_details, website_url: "javascript:alert(1)",
                      social_urls: [ "javascript:alert(2)", "https://example.com/ok" ])

      get deputy_path(deputy)

      expect(response.body).not_to include("javascript:")
      expect(response.body).to include("https://example.com/ok")
    end

    it "escapes API-provided text" do
      deputy = create(:deputy, name: "<script>alert(1)</script>")

      get deputy_path(deputy)

      expect(response.body).not_to include("<script>alert(1)</script>")
    end

    it "is a 404 for unknown deputies" do
      get deputy_path(id: 0)

      expect(response).to have_http_status(:not_found)
    end
  end

  describe "locale" do
    it "defaults to pt-BR, honours ?locale=en and ignores unknown locales" do
      get root_path
      expect(response.body).to include('lang="pt-BR"', "Conheça seus deputados")

      get root_path(locale: "en")
      expect(response.body).to include('lang="en"', "Get to know your deputies")

      get root_path(locale: "xx")
      expect(response.body).to include('lang="pt-BR"')
    end
  end

  context "when Elasticsearch is unavailable" do
    before do
      allow(Deputy).to receive(:search).and_raise(Faraday::ConnectionFailed, "down")
      create(:deputy, name: "Maria Silva", party: party, state: state)
      create(:deputy, name: "José Souza", party: create(:party, identifier: "PL"), state: create(:state, abbreviation: "RJ"))
    end

    it "falls back to a database search on the deputies page" do
      get deputies_path(q: "silva")

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Maria Silva", "1 deputado encontrado")
      expect(response.body).not_to include("José Souza")
    end

    it "still filters by state and party" do
      get deputies_path(uf: "RJ")
      expect(response.body).to include("José Souza")
      expect(response.body).not_to include("Maria Silva")

      get deputies_path(partido: "PT")
      expect(response.body).to include("Maria Silva")
    end

    it "searches party identifiers too" do
      get deputies_path(q: "PL")

      expect(response.body).to include("José Souza")
    end

    it "still serves autocomplete" do
      get suggestions_deputies_path(q: "sou")

      expect(response.body).to include("José Souza")
    end

    it "shows an empty state" do
      get deputies_path(q: "zzzz")

      expect(response.body).to include("Nenhum deputado encontrado")
    end
  end

  describe "search against Elasticsearch", :search do
    before do
      sp = create(:state, abbreviation: "SP", name: "São Paulo")
      rj = create(:state, abbreviation: "RJ", name: "Rio de Janeiro")
      pt = create(:party, identifier: "PT")
      pl = create(:party, identifier: "PL")
      create(:deputy, name: "João Silva", party: pt, state: sp)
      create(:deputy, name: "Maria Souza", party: pl, state: rj)
      refresh_search_index
    end

    it "finds by name ignoring accents, and by party identifier" do
      get deputies_path(q: "joao")
      expect(response.body).to include("João Silva")
      expect(response.body).not_to include("Maria Souza")

      get deputies_path(q: "PL")
      expect(response.body).to include("Maria Souza")
    end

    it "filters by state and party" do
      get deputies_path(uf: "RJ")
      expect(response.body).to include("Maria Souza")
      expect(response.body).not_to include("João Silva")
    end

    it "serves ranked autocomplete suggestions as an HTML fragment" do
      get suggestions_deputies_path(q: "mar")

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('role="option"', "Maria Souza")
      expect(response.body).not_to include("<html")
    end
  end
end
