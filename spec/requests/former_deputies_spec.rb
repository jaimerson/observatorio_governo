require "rails_helper"

# Every list of current deputies must leave out the ones who left. Add new lists here.
RSpec.describe "former deputies", type: :request do
  let!(:current) { create(:deputy, name: "Ana Atual", photo_url: "https://www.camara.leg.br/atual.jpg") }
  let!(:former) { create(:deputy, :former, name: "Ana Antiga", photo_url: "https://www.camara.leg.br/antiga.jpg") }

  def path(deputy) = deputy_path(deputy)

  it "leaves them out of the index and the search (database fallback)" do
    [ {}, { q: "Ana" } ].each do |params|
      get "/deputados", params: params

      expect(response.body).to include(path(current))
      expect(response.body).not_to include(path(former))
    end
  end

  it "leaves them out of the suggestions" do
    get suggestions_deputies_path, params: { q: "Ana" }

    expect(response.body).to include("Ana Atual")
    expect(response.body).not_to include("Ana Antiga")
  end

  it "leaves them out of the home photo cloud" do
    get "/"

    expect(response.body).to include("atual.jpg")
    expect(response.body).not_to include("antiga.jpg")
  end

  it "leaves all their pages out of the sitemap" do
    [ current, former ].each do |deputy|
      create(:expense_month, deputy: deputy)
      deputy.propositions << create(:proposition)
    end

    expect(SitemapEntries.call.map { |entry| entry.deputy.id }.uniq).to eq([ current.id ])
  end

  it "leaves them out of the daily statistics pass" do
    expect(Deputy.in_stats_pass).to contain_exactly(current)
  end

  it "keeps someone who just left in the statistics pass until their time in office is closed" do
    period = create(:office_period, deputy: former)
    expect(Deputy.in_stats_pass).to contain_exactly(current, former)

    period.update!(ended_on: Date.current)
    expect(Deputy.in_stats_pass).to contain_exactly(current)
  end

  it "keeps a former deputy's page, marked as not in office" do
    get path(former)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(I18n.t("deputies.show.former"))
  end

  it "does not mark a deputy in office, or one whose details have not arrived" do
    [ current, create(:deputy, situation: nil) ].each do |deputy|
      get path(deputy)

      expect(response.body).not_to include(I18n.t("deputies.show.former"))
    end
  end

  it "keeps them out of the search index, and takes one out when they leave", :search do
    refresh_search_index
    expect(DeputySearch.suggest("Ana").map(&:name)).to eq([ "Ana Atual" ])

    current.update!(situation: "Fim de Mandato")
    refresh_search_index

    expect(Deputy.search("Ana").total_count).to eq(0)
  end
end
