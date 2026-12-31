require "rails_helper"

# Every page but the home page says where it is.
RSpec.describe "Breadcrumbs", type: :request do
  def crumbs
    nav = Nokogiri::HTML(response.body).at_css("nav[aria-label='#{I18n.t('breadcrumbs.label')}']")
    nav&.css("li")&.map { |item| item.text.delete_prefix("/").squish.delete_prefix("/ ") }
  end

  it "are on the public pages" do
    deputy = create(:deputy, name: "Maria Silva")
    state = create(:state)
    party = create(:party, seated: true)

    [ deputies_path, deputy_path(deputy), deputy_expenses_path(deputy), deputy_projects_path(deputy),
      deputy_votes_path(deputy), deputy_assets_path(deputy), parties_path, party_path(party),
      propositions_party_path(party), expenses_party_path(party), states_path, state_path(state), propositions_path,
      news_path, terms_path, privacy_path, cookies_policy_path, login_path ].each do |path|
      get path

      expect(crumbs&.first).to eq("Início"), path
    end

    get deputy_expenses_path(deputy)
    expect(crumbs).to eq([ "Início", "Deputados", "Maria Silva", "Gastos" ])
  end

  it "are on the signed-in pages" do
    OmniAuth.config.test_mode = true
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: "google_oauth2", uid: "g-1", info: { name: "Ana", email: "ana@example.com", email_verified: true }
    )
    allow(AuthSettings).to receive(:google?).and_return(true)
    post "/auth/google_oauth2"
    follow_redirect! while response.location.to_s.include?("/auth/")

    [ account_path, following_path, feed_path ].each do |path|
      get path

      expect(crumbs&.first).to eq("Início"), path
    end
    post follow_path, params: { alvo: "deputado", alvo_id: create(:deputy).id } # asks for consent first
    expect(crumbs).to eq([ "Início", "Seguir" ])
  ensure
    OmniAuth.config.mock_auth.clear
    OmniAuth.config.test_mode = false
  end
end
