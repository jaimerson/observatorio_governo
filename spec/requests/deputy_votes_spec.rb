require "rails_helper"

RSpec.describe "A deputy's votes", type: :request do
  let(:deputy) { create(:deputy) }

  def vote_on(day, choice: "Sim")
    voting = create(:voting, voted_on: day, registered_at: day.in_time_zone + 15.hours, description: "Votação #{day}")
    Vote.create!(voting: voting, deputy: deputy, choice: choice)
    voting
  end

  it "shows the latest votes on the page with the bill and a load-more button" do
    voting = vote_on(Date.new(2026, 1, 1))
    bill = Proposition.create!(external_id: 5, type_code: "PL", number: 9, year: 2025, summary: "Cria algo.")
    VotingProposition.create!(voting: voting, proposition: bill)
    (2..11).each { |i| vote_on(Date.new(2026, 1, i)) }

    get deputy_path(deputy)

    expect(response.body).to include("Votação 2026-01-11").and include(t_more)
    expect(response.body).not_to include("Votação 2026-01-01")
    expect(response.body).to include('id="votes_page_2"')
  end

  it "loads older votes as a Turbo Frame, without the layout's chrome" do
    voting = vote_on(Date.new(2026, 1, 1))
    bill = Proposition.create!(external_id: 5, type_code: "PL", number: 9, year: 2025, summary: "Cria algo.")
    VotingProposition.create!(voting: voting, proposition: bill)
    (2..11).each { |i| vote_on(Date.new(2026, 1, i)) }

    get deputy_votes_path(deputy, pagina: 2), headers: { "Turbo-Frame" => "votes_page_2" }

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("PL 9/2025").and include("Cria algo.")
    expect(response.body).not_to include(t_more)
  end

  it "lists a bill once, with the deputy's latest vote on it" do
    bill = Proposition.create!(external_id: 5, type_code: "PL", number: 9, year: 2025, summary: "Cria algo.")
    first = vote_on(Date.new(2026, 1, 1), choice: "Não")
    last = vote_on(Date.new(2026, 1, 5), choice: "Sim")
    [ first, last ].each { |voting| VotingProposition.create!(voting: voting, proposition: bill) }

    get deputy_path(deputy)

    expect(response.body.scan("PL 9/2025").size).to eq(1)
    expect(response.body).to include(%(>Sim</span>))
    expect(response.body).not_to include(%(>Não</span>))
  end

  it "says so when there are no votes" do
    get deputy_path(deputy)

    expect(response.body).to include(I18n.t("deputies.show.votes.none"))
  end

  def t_more = I18n.t("deputy_votes.more")
end
