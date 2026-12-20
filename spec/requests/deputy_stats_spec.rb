require "rails_helper"

RSpec.describe "Deputy statistics", type: :request do
  let(:deputy) { create(:deputy) }
  let(:body) { CGI.unescapeHTML(response.body) }

  before { create(:legislature, external_id: 57, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31)) }

  it "shows placeholders, with no numbers, while nothing is fetched" do
    get deputy_path(deputy)

    expect(body.scan("Em breve").size).to be >= 5 # four stat cards and the votes
    expect(body).not_to include("R$")
  end

  it "shows what has been fetched, flagging partial figures" do
    create(:office_period, deputy: deputy, started_on: Date.new(2023, 2, 1))
    create(:expense_month, deputy: deputy, year: 2026, month: 12, total_cents: 123_456_78)
    deputy.update!(propositions_fetched_at: Time.current)
    bill = create(:proposition, presented_on: Date.new(2025, 1, 1), status_code: Proposition::BECAME_LAW, status_fetched_at: Time.current)
    deputy.proposition_authorships.create!(proposition: bill)

    get deputy_path(deputy)

    expect(body).to include("R$ 123.457", "Parcial", "meses já carregados", "Projetos que viraram lei", "Em exercício em 1 legislatura, desde 2023")
  end

  it "is translated" do
    create(:office_period, deputy: deputy, started_on: Date.new(2023, 2, 1))
    create(:expense_month, deputy: deputy, year: 2026, month: 12, total_cents: 5_000)

    get deputy_path(deputy, locale: "en")

    expect(body).to include("Partial", "months loaded so far", "In office across 1 legislature")
  end

  it "doesn't expose anything about suppliers or documents" do
    create(:office_period, deputy: deputy, started_on: Date.new(2023, 2, 1))
    create(:expense_month, deputy: deputy, year: 2026, month: 12, pages: { "1" => { "cents" => 1, "items" => 1 } })

    get deputy_path(deputy)

    expect(body).not_to match(/fornecedor|cnpj|supplier/i)
  end
end
