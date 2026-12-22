require "rails_helper"

RSpec.describe "Deputy stats lists", type: :request do
  let(:deputy) { create(:deputy) }
  def body = CGI.unescapeHTML(response.body)

  before { create(:legislature, external_id: 57, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31)) }

  def authored(**attributes) = create(:proposition, **attributes).tap { |bill| deputy.proposition_authorships.create!(proposition: bill) }

  describe "projects" do
    let!(:law) do
      authored(type_code: "PL", number: 10, year: 2025, summary: "Dispõe sobre algo", presented_on: Date.new(2025, 3, 1), status_code: Proposition::BECAME_LAW,
               status_description: "Transformado em Norma Jurídica", status_fetched_at: Time.current, full_text_url: "https://www.camara.leg.br/inteiro-teor?codteor=1")
    end
    let!(:pending) { authored(type_code: "PEC", number: 3, year: 2025, summary: "Altera a Constituição", presented_on: Date.new(2025, 4, 1)) }
    let!(:old) { authored(type_code: "PL", number: 1, year: 2019, summary: "Projeto antigo", presented_on: Date.new(2019, 4, 1)) }

    it "lists this legislature's bills with their status and a link to the full text" do
      get deputy_projects_path(deputy)

      expect(response).to have_http_status(:ok)
      expect(body).to include("PL 10/2025", "Dispõe sobre algo", "Transformado em Norma Jurídica", "PEC 3/2025", "Situação ainda não conferida")
      expect(body).to include('href="https://www.camara.leg.br/inteiro-teor?codteor=1"', "Ver inteiro teor na Câmara")
      expect(body).to include("Ver na Câmara", "https://www.camara.leg.br/proposicoesWeb/fichadetramitacao?idProposicao=")
      expect(body).not_to include("Projeto antigo")
      expect(body).to include("1 projeto ainda não foi conferida").or include("não foi conferida")
    end

    it "can show only the approved ones, or every mandate" do
      get deputy_projects_path(deputy, filtro: "aprovados")
      expect(body).to include("Projetos aprovados", "PL 10/2025")
      expect(body).not_to include("PEC 3/2025")

      get deputy_projects_path(deputy, periodo: "todos")
      expect(body).to include("Projeto antigo", "Em todos os mandatos")
    end

    it "is translated and paginates" do
      25.times { |n| authored(number: 100 + n, presented_on: Date.new(2025, 5, 1)) }

      get deputy_projects_path(deputy, locale: "en")
      expect(body).to include("Proposed bills", "Page 1 of 2")

      get deputy_projects_path(deputy, pagina: 2)
      expect(response).to have_http_status(:ok)
    end

    it "404s for an unknown deputy" do
      get "/deputados/0/projetos"
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "expenses" do
    let!(:month) { create(:expense_month, deputy: deputy, year: 2026, month: 11, total_cents: 1_500_00, items_count: 2) }

    before do
      create(:expense_month, deputy: deputy, year: 2026, month: 10, total_cents: 800_00)
      month.expenses.create!(page: 1, kind: "TELEFONIA", supplier_name: "OPERADORA SA", issued_on: Date.new(2026, 11, 4), document_cents: 1_000_00,
                             document_url: "https://www.camara.leg.br/doc/1.pdf")
      month.expenses.create!(page: 1, kind: "COMBUSTÍVEIS", supplier_name: "POSTO LTDA", issued_on: Date.new(2026, 11, 9), document_cents: 600_00,
                             disallowed_cents: 100_00)
    end

    it "lists the documents of the latest month, with the months to pick from" do
      get deputy_expenses_path(deputy)

      expect(response).to have_http_status(:ok)
      expect(body).to include("OPERADORA SA", "POSTO LTDA", "Telefonia", "R$1.500,00".sub("R$", "R$ "), "glosa: R$ 100,00")
      expect(body).to include('href="https://www.camara.leg.br/doc/1.pdf"', "novembro de 2026", "Mês anterior")
    end

    it "draws the months as a chart whose points select the month shown in the table" do
      get deputy_expenses_path(deputy)

      expect(body).to include('data-controller="chart-tooltip"', "10-2026: R$ 800,00", "11-2026: R$ 1.500,00")
      expect(body).to include(%(href="#{deputy_expenses_path(deputy, ano: 2026, mes: 10)}"))
      expect(body.index("OPERADORA SA")).to be < body.index("Gastos mês a mês") # the table comes first
    end

    it "shows another month on request" do
      get deputy_expenses_path(deputy, ano: 2026, mes: 10)
      expect(body).to include("outubro de 2026")
    end

    it "says so while nothing is loaded" do
      get deputy_expenses_path(create(:deputy))
      expect(body).to include("ainda estão sendo carregados")
    end
  end

  it "is linked from the cards" do
    create(:office_period, deputy: deputy, started_on: Date.new(2023, 2, 1))
    create(:expense_month, deputy: deputy, year: 2026, month: 12, total_cents: 5_000)
    deputy.update!(propositions_fetched_at: Time.current)

    get deputy_path(deputy)

    expect(body).to include(%(href="#{deputy_expenses_path(deputy)}"), %(href="#{deputy_projects_path(deputy)}"), %(href="#{deputy_projects_path(deputy, filtro: 'aprovados')}"))
  end
end
