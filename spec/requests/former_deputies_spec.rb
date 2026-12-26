require "rails_helper"

# Who appears where: search, lists and the sitemap cover everyone (tagged); the photo cloud only who is in office;
# recurring jobs the active ones (in office or on temporary leave). Add new lists here.
RSpec.describe "deputies who are not in office", type: :request do
  let!(:legislature) { create(:legislature) }
  let!(:current) { create(:deputy, name: "Ana Zulmira", photo_url: "https://www.camara.leg.br/atual.jpg") }
  let!(:former) { create(:deputy, :former, name: "Ana Antiga", photo_url: "https://www.camara.leg.br/antiga.jpg") }
  let!(:on_leave) do
    create(:deputy, name: "Ana Licenciada", situation: "Licença", legislature: legislature, photo_url: nil)
  end

  def path(deputy) = deputy_path(deputy)
  def tag(key) = I18n.t("deputies.status.#{key}")

  it "lists and finds everyone, the others tagged (database fallback)" do
    [ {}, { q: "Ana" } ].each do |params|
      get "/deputados", params: params

      expect(response.body).to include(path(current), path(former), path(on_leave), tag(:term_ended), tag(:on_leave))
    end
  end

  it "puts those in office first in a search" do
    get "/deputados", params: { q: "Ana" }

    expect(response.body.index(path(current))).to be < response.body.index(path(former))
  end

  it "suggests everyone, those in office first, the others tagged" do
    get suggestions_deputies_path, params: { q: "Ana" }

    expect(response.body).to include("Ana Antiga", tag(:term_ended))
    expect(response.body.index("Ana Zulmira")).to be < response.body.index("Ana Antiga")
  end

  it "does the same in the search index", :search do
    refresh_search_index

    expect(DeputySearch.new(query: "Ana").results.deputies.first).to eq(current)
    expect(DeputySearch.new.results.total).to eq(3)
    expect(DeputySearch.suggest("Ana").first).to eq(current)
    expect(DeputySearch.suggest("Ana")).to include(former, on_leave)
  end

  it "keeps the home photo cloud to deputies in office" do
    get "/"

    expect(response.body).to include("atual.jpg")
    expect(response.body).not_to include("antiga.jpg")
  end

  it "lists all their pages in the sitemap" do
    expect(SitemapEntries.call.map { |entry| entry.deputy.id }).to contain_exactly(current.id, former.id, on_leave.id)
  end

  it "tags every status the API has, on the deputy's page" do
    Deputy::STATUS_TAGS.each do |situation, key|
      former.update!(situation: situation)

      get path(former)

      expect(response.body).to include(tag(key))
    end
  end

  it "invents no tag for a status it does not know, or for someone in office" do
    former.update!(situation: "Outra coisa")

    [ former, current, create(:deputy, situation: nil) ].each do |deputy|
      get path(deputy)

      Deputy::STATUS_TAGS.each_value { |key| expect(response.body).not_to include(tag(key)) }
    end
  end

  it "counts as active who is in office or on leave from the current legislature" do
    long_gone = create(:legislature, starts_on: Date.new(1995, 2, 1), ends_on: Date.new(1999, 1, 31))
    create(:deputy, situation: "Licença", legislature: long_gone)

    expect(Deputy.active).to contain_exactly(current, on_leave)
    expect(StatsChain.pass).to contain_exactly(current, on_leave)
  end

  it "keeps someone who just left in the statistics pass until their time in office is closed" do
    period = create(:office_period, deputy: former)
    expect(StatsChain.pass).to include(former)

    period.update!(ended_on: Date.current)
    expect(StatsChain.pass).not_to include(former)
  end

  it "notices that a bill of a deputy on leave was approved" do
    on_leave.update!(history_fetched_at: Time.current, propositions_fetched_at: Time.current)
    bill = create(:proposition, presented_on: Date.current)
    on_leave.propositions << bill

    step = StatsChain.next_step(on_leave)
    expect(step).to have_attributes(kind: :status, arguments: [ bill.external_id ])
    PropositionImporter.status(bill, "dados" => { "statusProposicao" => { "codSituacao" => Proposition::BECAME_LAW } })

    expect(DeputyPageQuery.call(on_leave.id).stats.bills.approved_total).to eq(1)
  end
end
