require "rails_helper"

# Many deputies of the past have next to nothing on record: no party, state, birth date, history or bills.
RSpec.describe "a long gone deputy's page", type: :request do
  let!(:legislature) { create(:legislature, external_id: 57) }
  let(:deputy) do
    create(:deputy, :former, situation: nil, photo_url: nil, details_fetched_at: Time.current)
  end

  def page = Nokogiri::HTML(response.body)

  it "renders with nothing but a name, with no status invented" do
    get deputy_path(deputy)

    expect(response).to have_http_status(:ok)
    expect(response.body).to include(deputy.name, I18n.t("deputies.show.soon"))
    Deputy::STATUS_TAGS.each_value { |key| expect(response.body).not_to include(I18n.t("deputies.status.#{key}")) }
  end

  it "says there is no data, rather than coming soon, once all there is has been collected" do
    legislature.update!(members_fetched_at: Time.current)
    deputy.update!(history_fetched_at: Time.current, propositions_fetched_at: Time.current,
                   backfill_completed_at: Time.current)

    get deputy_path(deputy)

    expect(page.text).to include(I18n.t("deputies.show.no_data"))
    expect(page.text).not_to include(I18n.t("deputies.show.soon"))
  end

  it "says the data may be incomplete, not that there is none, for what we failed to read" do
    deputy.update!(backfill_completed_at: Time.current)

    get deputy_path(deputy)

    expect(page.text).to include(I18n.t("deputies.show.incomplete_hint"))
    expect(page.text).not_to include(I18n.t("deputies.show.no_data"), I18n.t("deputies.show.soon"))
  end

  it "shows what was spent even when their history does not say when they served" do
    deputy.update!(history_fetched_at: Time.current, backfill_completed_at: Time.current)
    create(:legislature, external_id: 53, starts_on: Date.new(2007, 2, 1), ends_on: Date.new(2011, 1, 31))
      .memberships.create!(deputy: deputy)
    create(:expense_month, deputy: deputy, year: 2010, month: 3, total_cents: 123_400)

    get deputy_path(deputy)

    expect(page.text).to include("1.234", I18n.t("deputies.show.stats.spending.since", year: 2009))
  end

  it "is listed, searchable and in the sitemap, but not in the photo cloud" do
    deputy.update!(photo_url: "https://www.camara.leg.br/antigo.jpg")

    expect(SitemapEntries.call.map { |entry| entry.deputy.id }.uniq).to eq([ deputy.id ])
    expect(Deputy.active).to be_empty
    expect(Deputy.random_photo_urls(5)).to be_empty
    expect(DeputySearch.new.results.total).to eq(1)
    expect(Deputy.not_active).to eq([ deputy ])
  end
end
