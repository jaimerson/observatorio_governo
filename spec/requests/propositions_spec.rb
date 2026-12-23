require "rails_helper"

RSpec.describe "A bill's page", type: :request do
  let(:author) { create(:deputy, name: "Autora Teste") }
  let(:bill) do
    Proposition.create!(external_id: 77, type_code: "PL", number: 5, year: 2024, summary: "Altera a lei.",
                        presented_on: Date.new(2024, 1, 2), status_code: 1140, status_description: "Transformado em Norma",
                        status_fetched_at: Time.current)
  end
  let(:voting) { create(:voting, description: "Aprovado o texto-base.", approved: true) }

  before do
    PropositionAuthorship.create!(deputy: author, proposition: bill)
    VotingProposition.create!(voting: voting, proposition: bill)
    Vote.create!(voting: voting, deputy: author, choice: "Sim", party_code: "PT")
  end

  it "shows the bill, its authors linked to their pages, and the results of the roll call" do
    get proposition_path(bill)

    body = CGI.unescapeHTML(response.body)
    expect(response).to have_http_status(:ok)
    expect(body).to include("PL 5/2024", "Altera a lei.", "Autora Teste", "Aprovado pela Câmara",
                            "Aprovado o texto-base.", "Votos por partido", "PT")
    expect(response.body).to include(deputy_path(author))
    expect(response.body).to include(proposition_voting_path(bill, voting.external_id))
  end

  it "loads the full table of one voting as a Turbo Frame" do
    get proposition_voting_path(bill, voting.external_id)

    expect(response.body).to include("Autora Teste", "Sim", "voting_#{voting.id}")
  end

  it "is a 404 for an unknown bill or a voting that is not about it" do
    get proposition_path(1)
    expect(response).to have_http_status(:not_found)

    other = create(:voting)
    get proposition_voting_path(bill, other.external_id)
    expect(response).to have_http_status(:not_found)
  end

  it "links the bill's title from the deputy's votes card" do
    get deputy_path(author)

    expect(response.body).to include(proposition_path(bill))
  end

  describe "the list" do
    let!(:silent) { Proposition.create!(external_id: 78, type_code: "PL", number: 6, year: 2024, summary: "Sem votação.") }

    it "lists only the bills that were voted on by name, and breadcrumbs lead back to it" do
      get propositions_path

      expect(response.body).to include("PL 5/2024").and include(proposition_path(bill))
      expect(response.body).not_to include("Sem votação.")

      get proposition_path(bill)
      expect(response.body).to include(%(href="#{propositions_path}"), "aria-current=\"page\"")
    end

    it "puts the bill presented most recently first" do
      newer = Proposition.create!(external_id: 79, type_code: "PL", number: 7, year: 2026, summary: "Mais recente.",
                                  presented_on: Date.new(2026, 2, 1))
      later = create(:voting)
      VotingProposition.create!(voting: later, proposition: newer)
      Vote.create!(voting: later, deputy: author, choice: "Não", party_code: "PT")

      get propositions_path

      expect(response.body.index(proposition_path(newer))).to be < response.body.index(proposition_path(bill))
    end

    it "searches as you type: no button, the form submits itself and only the results frame is replaced" do
      get propositions_path

      expect(response.body).to include('data-controller="auto-submit"', 'id="propositions_results"')
      expect(Nokogiri::HTML(response.body).css('form[data-controller="auto-submit"] [type="submit"]')).to be_empty
    end

    it "searches by number or description and ignores wildcards" do
      get propositions_path(q: "pl 5/2024")
      expect(response.body).to include(proposition_path(bill))

      get propositions_path(q: "inexistente")
      expect(response.body).not_to include(proposition_path(bill))

      get propositions_path(q: "%")
      expect(response.body).not_to include(proposition_path(bill))
    end
  end
end
