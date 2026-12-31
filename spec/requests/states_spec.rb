require "rails_helper"

RSpec.describe "State pages", type: :request do
  let(:state) { create(:state, abbreviation: "PE", name: "Pernambuco") }
  let(:abc) { create(:party, identifier: "ABC") }
  let(:xyz) { create(:party, identifier: "XYZ") }

  def member(name, party:, situation: "Exercício", of: state)
    create(:deputy, name: name, party: party, state: of, situation: situation)
  end

  it "lists the states with their sitting deputies" do
    member("Ana", party: abc)

    get states_path

    expect(response.body).to include("Pernambuco", "1 deputado em exercício", state_path(state))
  end

  it "shows the bench, filtered by party, with its bills and spending" do
    create(:legislature, external_id: 57, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31))
    ana = member("Ana Souza", party: abc)
    member("Bruno Lima", party: xyz)
    member("Carla Reis", party: abc, situation: "Licença")
    elsewhere = member("Davi Rocha", party: abc, of: create(:state, abbreviation: "SP"))
    [ [ ana, 11 ], [ elsewhere, 22 ] ].each do |deputy, number|
      bill = Proposition.create!(external_id: number, type_code: "PL", number: number, year: 2024,
                                 presented_on: Date.new(2024, 5, 1))
      PropositionAuthorship.create!(deputy: deputy, proposition: bill)
      month = deputy.expense_months.create!(year: 2024, month: 3, fetched_at: Time.current)
      month.expenses.create!(page: 1, issued_on: Date.new(2024, 3, 2), document_cents: number * 10_000)
    end

    get state_path(state)
    expect(response.body).to include("Ana Souza", "Bruno Lima", "PL 11/2024", "R$ 1.100")
    expect(response.body).not_to include("Carla Reis", "Davi Rocha", "PL 22/2024")

    get state_path(state, partido: "abc", ano: "2024")
    expect(response.body).not_to include("Bruno Lima")
  end

  it "keeps each form's filters when the other is submitted" do
    ana = member("Ana", party: abc)
    bill = Proposition.create!(external_id: 33, type_code: "PL", number: 33, year: 2024, presented_on: Date.new(2024, 5, 1))
    PropositionAuthorship.create!(deputy: ana, proposition: bill)

    get state_path(state, partido: "ABC", ano: "2024")

    expect(response.body).to include('type="hidden" name="ano" value="2024"', 'type="hidden" name="partido" value="ABC"')
  end

  it "ignores filters that match nothing" do
    get state_path(state, partido: "'--", ano: "abc", pagina: "99")

    expect(response).to have_http_status(:ok)
  end

  it "is in the sitemap" do
    state

    sitemap = sitemap_files

    expect(sitemap).to include("/estados/pe")
  end

  it "has no page for an unknown state" do
    get "/estados/zz"

    expect(response).to have_http_status(:not_found)
  end
end

RSpec.describe "The state pill on a deputy's page", type: :request do
  it "links to the state's page" do
    state = create(:state, name: "Pernambuco", abbreviation: "PE")
    deputy = create(:deputy, state: state)

    get deputy_path(deputy)

    link = Nokogiri::HTML(response.body).css("a").find { |a| a.text.strip == "Pernambuco" }
    expect(link["href"]).to eq(state_path(state))
  end
end
