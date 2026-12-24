require "rails_helper"

RSpec.describe "Deputy declared assets", type: :request do
  let(:deputy) { create(:deputy, cpf: "12345678901") }
  def body = CGI.unescapeHTML(response.body)

  def declare(year, lines, **attributes)
    candidacy = create(:candidacy, deputy: deputy, election_year: year, cpf: "12345678901",
                                   assets_total_cents: lines.sum { |l| l[:value_cents] }, assets_count: lines.size, **attributes)
    lines.each_with_index { |line, i| create(:declared_asset, candidacy: candidacy, order_number: i + 1, **line) }
    candidacy
  end

  describe "the page" do
    before do
      declare(2018, [ { type_name: "Casa", description: "CASA NA RUA DOS BOBOS 0", value_cents: 100_000_00 } ], result: "SUPLENTE")
      declare(2022, [ { type_name: "Terreno", description: "UM TERRENO MEDINDO 13X75 NA RUA SEIS", value_cents: 2_000_000 },
                      { type_name: "Veículo", description: "AUTOMÓVEL GOL 2012", value_cents: 15_000_00 } ])
    end

    it "shows the latest election's assets, descriptions included, with the total and the totals by type" do
      get deputy_assets_path(deputy)

      expect(response).to have_http_status(:ok)
      expect(body).to include("Bens declarados", "Eleições 2022", "UM TERRENO MEDINDO 13X75 NA RUA SEIS", "AUTOMÓVEL GOL 2012",
                              "R$ 20.000,00", "R$ 15.000,00", "R$ 35.000,00", "2 bens declarados", "Por tipo de bem",
                              "Deputado federal", "PT-SP", "Eleito por qp")
      expect(body).not_to include("CASA NA RUA DOS BOBOS")
      expect(body).to include("valores de mercado")
    end

    it "shows another year, linking the years, from /bens-declarados/:ano" do
      expect(deputy_assets_path(deputy, ano: 2018)).to end_with("/bens-declarados/2018")

      get deputy_assets_path(deputy, ano: 2018)

      expect(body).to include("Eleições 2018", "CASA NA RUA DOS BOBOS 0", "R$ 100.000,00", "Resultado: Suplente")
      expect(body).not_to include("UM TERRENO MEDINDO")
      expect(response.body).to include(%(href="#{deputy_assets_path(deputy, ano: 2022)}"))
      expect(response.body).to match(/aria-current="page"[^>]*>2018</)
    end

    it "is a 404 for an election without a declaration, and for a malformed year" do
      get deputy_assets_path(deputy, ano: 2010)
      expect(response).to have_http_status(:not_found)

      get "/deputados/#{deputy.to_param}/bens-declarados/abc"
      expect(response).to have_http_status(:not_found)
    end

    it "is translated" do
      get deputy_assets_path(deputy, locale: "en")

      expect(body).to include("Declared assets", "2022 elections", "All assets", "not market values")
    end

    it "never shows the CPF" do
      get deputy_assets_path(deputy)

      expect(response.body).not_to include("12345678901")
    end

    it "says so when the candidate declared nothing" do
      create(:candidacy, deputy: deputy, election_year: 2026, assets_total_cents: 0, assets_count: 0)

      get deputy_assets_path(deputy)

      expect(body).to include("Eleições 2026", "R$ 0,00", "Nenhum bem declarado", "não declarou nenhum bem")
    end
  end

  it "does not invent data for a deputy without declarations" do
    get deputy_assets_path(deputy)

    expect(response).to have_http_status(:ok)
    expect(body).to include("Ainda não carregamos nenhuma declaração de bens")
    expect(body).not_to include("R$")
  end

  describe "on the deputy's page" do
    it "shows the chart, one point per election linking to its assets, and a link to the latest" do
      declare(2018, [ { value_cents: 100_000_00 } ])
      declare(2022, [ { value_cents: 300_000_00 } ])

      get deputy_path(deputy)

      expect(body).to include("Patrimônio declarado", "2018: R$ 100.000,00", "2022: R$ 300.000,00",
                              "Ver os bens declarados em 2022", "não são valores de mercado")
      expect(response.body).to include(%(href="#{deputy_assets_path(deputy, ano: 2018)}"), %(href="#{deputy_assets_path(deputy)}"))
      expect(response.body).to include("<svg")
    end

    it "says there is nothing yet, without a chart" do
      get deputy_path(deputy)

      expect(body).to include("Patrimônio declarado", "Ainda não carregamos nenhuma declaração de bens deste deputado")
      expect(response.body).not_to include("Ver os bens declarados em")
    end

    it "runs the same queries for one election as for five" do
      counter = ->(*, payload) { (@queries += 1) unless payload[:name] == "SCHEMA" || payload[:sql].match?(/\A(BEGIN|COMMIT|SAVEPOINT|RELEASE)/) }
      count = lambda do
        @queries = 0
        ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { get deputy_path(deputy) }
        @queries
      end
      declare(2006, [ { value_cents: 1 } ])
      get deputy_path(deputy)
      few = count.call

      [ 2010, 2014, 2018, 2022 ].each { |year| declare(year, [ { value_cents: 1 }, { value_cents: 2 } ]) }

      expect(count.call).to eq(few)
    end
  end

  it "lists the page in the sitemap, once a declaration exists" do
    get "/sitemap.xml"
    expect(response.body).not_to include("bens-declarados")

    declare(2022, [ { value_cents: 1 } ])
    get "/sitemap.xml"

    expect(response.body).to include("#{deputy_assets_path(deputy)}")
  end

  it "dates the sitemap entry by the latest import of the lines, even when the totals did not move" do
    candidacy = declare(2022, [ { value_cents: 1 } ])
    candidacy.update_columns(updated_at: 2.years.ago)
    candidacy.declared_assets.update_all(imported_at: Time.utc(2026, 12, 20))

    entry = SitemapEntries.call.find { |e| e.kind == "assets" }

    expect(entry.lastmod).to eq(Time.utc(2026, 12, 20))
  end
end
