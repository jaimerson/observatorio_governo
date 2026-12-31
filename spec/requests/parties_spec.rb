require "rails_helper"

RSpec.describe "Party pages", type: :request do
  let(:party) { create(:party, identifier: "ABC", name: "Partido ABC", members_count: 2) }
  let(:state) { create(:state, abbreviation: "PE", name: "Pernambuco") }
  let(:other_state) { create(:state, abbreviation: "SP", name: "São Paulo") }

  def member(name, state:, situation: "Exercício")
    create(:deputy, name: name, party: party, state: state, situation: situation)
  end

  def joined(deputy, from:, to: Date.new(2027, 1, 31), of: party)
    PartyMembership.create!(deputy: deputy, party_identifier: of.identifier, party_external_id: of.external_id,
                            started_on: from, ended_on: to)
  end

  def bill(number, presented_on, author)
    proposition = Proposition.create!(external_id: number, type_code: "PL", number: number, year: presented_on.year,
                                      presented_on: presented_on)
    PropositionAuthorship.create!(deputy: author, proposition: proposition)
  end

  it "lists the parties with their sitting deputies" do
    member("Ana", state: state)
    member("Bia", state: state, situation: "Licença")

    get parties_path

    expect(response.body).to include("Partido ABC", "1 deputado em exercício")
  end

  describe "parties of the past" do
    let!(:past) { create(:party, identifier: "PFL", name: "Partido da Frente Liberal", seated: false) }

    before { joined(create(:deputy, :former), from: Date.new(2003, 2, 1), to: Date.new(2007, 1, 31), of: past) }

    it "lists apart, and in the sitemap, those we have something about" do
      create(:party, identifier: "VAZIO", name: "Partido Vazio", seated: false)

      get parties_path
      expect(response.body).to include("Sem bancada na Câmara", "Partido da Frente Liberal")
      expect(response.body).not_to include("Partido Vazio")

      sitemap = sitemap_files
      expect(sitemap).to include(party_path(past))
      expect(sitemap).not_to include(propositions_party_path(past))
      expect(sitemap).not_to include("vazio")
    end

    it "flags its page, and only such pages" do
      get party_path(past)
      expect(response.body).to include("Sem bancada na Câmara")

      get party_path(party)
      expect(response.body).not_to include("Sem bancada na Câmara")
    end

    it "sends an earlier name of a renamed party to its current page" do
      current = create(:party, external_id: 37_906, identifier: "PL")
      earlier = create(:party, external_id: 36_814, identifier: "PR", seated: false)

      get party_path(earlier)

      expect(response).to redirect_to(party_path(current))
      expect(Party.listed).not_to include(earlier)
    end
  end

  it "shows the sitting members, filtered by state, and the leader" do
    ana = member("Ana Souza", state: state)
    member("Bruno Lima", state: other_state)
    member("Carla Reis", state: state, situation: "Licença")
    party.update!(leader: ana)

    get party_path(party)
    expect(response.body).to include("Ana Souza", "Bruno Lima", "Líder na Câmara")
    expect(response.body).not_to include("Carla Reis")

    get party_path(party, uf: "PE")
    expect(response.body).not_to include("Bruno Lima")
  end

  it "filters by state from the pills, the selected one clearing the filter" do
    member("Ana", state: state)
    member("Bruno", state: other_state)
    pill = ->(abbreviation) { response.parsed_body.css("li a").find { |a| a.at_css("abbr")&.text == abbreviation } }

    get party_path(party)
    expect(pill.("PE")["href"]).to eq(party_path(party, uf: "PE", anchor: "members-heading"))

    get party_path(party, uf: "PE")
    expect(pill.("PE")["href"]).to eq(party_path(party, anchor: "members-heading"))
    expect(pill.("PE")["aria-current"]).to eq("true")
    expect(pill.("SP")["aria-current"]).to be_nil
  end

  it "counts bills and spending by the party the deputy was in on their date" do
    create(:legislature, external_id: 57, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31))
    ana = member("Ana", state: state)
    joined(ana, from: Date.new(2024, 1, 1))
    bill(11, Date.new(2023, 5, 1), ana) # before joining
    bill(22, Date.new(2024, 5, 1), ana)
    month = ana.expense_months.create!(year: 2024, month: 3, fetched_at: Time.current)
    month.expenses.create!(page: 1, issued_on: Date.new(2024, 3, 2), document_cents: 123_400)
    old = ana.expense_months.create!(year: 2023, month: 3, fetched_at: Time.current)
    old.expenses.create!(page: 1, issued_on: Date.new(2023, 3, 2), document_cents: 900_000)

    get party_path(party)

    expect(response.body).to include("PL 22/2024", "1.234", "0 de 1 membros")
    expect(response.body).not_to include("PL 11/2023", "10.234")
  end

  it "breaks the spending down by month, kind and deputy, counting only their time in the party" do
    create(:legislature, external_id: 57, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31))
    ana = member("Ana Souza", state: state)
    bia = member("Bia Reis", state: state)
    joined(ana, from: Date.new(2024, 1, 1))
    joined(bia, from: Date.new(2023, 2, 1))
    spend = lambda do |deputy, month, kind, cents|
      record = deputy.expense_months.find_or_create_by!(year: 2024, month: month, fetched_at: Time.current)
      record.expenses.create!(page: 1, kind: kind, issued_on: Date.new(2024, month, 2), document_cents: cents)
    end
    spend.(ana, 3, "COMBUSTÍVEIS", 100_000)
    spend.(bia, 3, "TELEFONIA", 50_000)
    spend.(bia, 4, "COMBUSTÍVEIS", 25_000)
    ana.expense_months.create!(year: 2023, month: 3, fetched_at: Time.current)
       .expenses.create!(page: 1, issued_on: Date.new(2023, 3, 2), document_cents: 900_000) # before joining

    get party_path(party)
    expect(response.body).to include(expenses_party_path(party))

    get expenses_party_path(party)
    text = response.parsed_body.at_css("main").text.squish
    expect(text).to include("R$ 1.750,00", "Março 2024 R$ 1.500,00", "Abril 2024 R$ 250,00",
                            "Combustíveis R$ 1.250,00", "Telefonia R$ 500,00")
    expect(text).to match(/Ana Souza PE R\$ 1\.000,00.*Bia Reis PE R\$ 750,00/)
    expect(text).not_to include("9.000")
  end

  it "has a spending page for a party with nothing spent" do
    get expenses_party_path(party)

    expect(response.body).to include("Nenhum gasto carregado")
  end

  it "counts what was done under the party's former ids, and says so" do
    create(:legislature, external_id: 57, starts_on: Date.new(2023, 2, 1), ends_on: Date.new(2027, 1, 31))
    pp = create(:party, external_id: 37_903, identifier: "PP")
    ana = create(:deputy, name: "Ana", party: pp, situation: "Exercício")
    PartyMembership.create!(deputy: ana, party_identifier: "PP", party_external_id: 36_809,
                            started_on: Date.new(2019, 2, 1), ended_on: Date.new(2023, 1, 31))
    PartyMembership.create!(deputy: ana, party_identifier: "PP", party_external_id: 37_903,
                            started_on: Date.new(2023, 2, 1), ended_on: Date.new(2027, 1, 31))
    bill(11, Date.new(2020, 5, 1), ana)
    bill(22, Date.new(2024, 5, 1), ana)

    get party_path(pp)

    expect(response.body).to include("PL 11/2020", "PL 22/2024", "nomes anteriores")
  end

  it "shows the 7 latest bills, with a link to all of them" do
    ana = member("Ana", state: state)
    joined(ana, from: Date.new(2023, 1, 1))
    (1..9).each { |n| bill(n, Date.new(2024, n, 1), ana) }

    get party_path(party)

    expect(response.body).to include("PL 9/2024", "PL 3/2024", "Ver todos os 9 projetos",
                                     propositions_party_path(party))
    expect(response.body).not_to include("PL 2/2024")
  end

  it "lists all the bills on their own page, filtered by year" do
    ana = member("Ana", state: state)
    joined(ana, from: Date.new(2023, 1, 1))
    bill(11, Date.new(2023, 5, 1), ana)
    bill(22, Date.new(2024, 5, 1), ana)

    get propositions_party_path(party)
    expect(response.body).to include("PL 11/2023", "PL 22/2024")

    get propositions_party_path(party, ano: "2024")
    expect(response.body).not_to include("PL 11/2023")
  end

  it "shows the size of the bench over the legislatures" do
    create(:legislature, external_id: 56, starts_on: Date.new(2019, 2, 1), ends_on: Date.new(2023, 1, 31))
    [ 1, 2 ].each { |id| PartyLegislatureMember.create!(party: party, legislature_number: 56, deputy_external_id: id) }

    get party_path(party)

    expect(response.body).to include("Tamanho da bancada", "56ª", "2019–2023")
  end

  it "ignores filters that match nothing" do
    get party_path(party, uf: "ZZ")
    expect(response).to have_http_status(:ok)

    get propositions_party_path(party, ano: "abc", tipo: "'--", pagina: "99")
    expect(response).to have_http_status(:ok)
  end

  it "is in the sitemap, with its bills while it has seats" do
    party.update!(seated: true)

    expect(sitemap_files).to include(party_path(party), propositions_party_path(party), expenses_party_path(party),
                                     propositions_path)
  end

  it "has no page for an unknown party" do
    get "/partidos/0-nada"

    expect(response).to have_http_status(:not_found)
  end
end

RSpec.describe "A party leader who is not in office", type: :request do
  it "carries the status tag next to the name" do
    leader = create(:deputy, name: "Ana Lima", situation: "Licença")
    party = create(:party, leader: leader)

    get party_path(party)

    expect(response.body).to include("Ana Lima", I18n.t("deputies.status.on_leave"))
  end
end
