require "rails_helper"

RSpec.describe "Following", type: :request do
  let(:deputy) { create(:deputy, name: "Maria Silva") }

  around do |example|
    OmniAuth.config.test_mode = true
    example.run
    OmniAuth.config.mock_auth.clear
    OmniAuth.config.test_mode = false
  end

  before { allow(AuthSettings).to receive(:google?).and_return(true) }

  def sign_in_as(name, **params)
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: "google_oauth2", uid: "g-#{name}",
      info: { name: name, email: "#{name}@example.com", email_verified: true }
    )
    post "/auth/google_oauth2", params: params
    follow_redirect! while response.location.to_s.include?("/auth/")
  end

  def follow(target = deputy, kind: "deputado", **params)
    post follow_path, params: { alvo: kind, alvo_id: target.id, **params }
  end

  it "sends a visitor to sign in and then back to the page" do
    get deputy_path(deputy)
    expect(response.body).to include(CGI.escapeHTML(login_path(volta: deputy_path(deputy))))

    get login_path(volta: deputy_path(deputy))
    sign_in_as("ana")

    expect(response).to redirect_to(deputy_path(deputy))
  end

  it "never sends anyone to another site after signing in" do
    [ "https://evil.test/x", "//evil.test", "/\\evil.test" ].each do |target|
      get login_path(volta: target)
      sign_in_as("ana")

      expect(response.location.to_s).not_to include("evil.test")
      post account_sign_out_path
    end
  end

  it "asks for consent before the first follow, and stores nothing without it" do
    sign_in_as("ana")

    follow

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.body).to include('name="follows_consent"')
    expect(Follow.count).to eq(0)

    2.times { follow(follows_consent: "1") }
    expect(response).to redirect_to(deputy_path(deputy))
    expect(Follow.sole.deputy).to eq(deputy)
    expect(User.sole.follows_consent_version).to eq(User::FOLLOWS_CONSENT_VERSION)
  end

  it "follows parties and states from their pages, lists them by category and unfollows" do
    party = create(:party, identifier: "ABC")
    state = create(:state, name: "Pernambuco", abbreviation: "PE")
    sign_in_as("ana", follows_consent: "1")
    follow
    follow(party, kind: "partido")
    expect(response).to redirect_to(party_path(party))
    follow(state, kind: "estado")

    [ deputy_path(deputy), party_path(party), state_path(state) ].each do |path|
      get path
      expect(response.body).to include("Deixar de seguir"), path
      expect(response.headers["Cache-Control"]).to include("no-store")
    end
    get following_path
    sections = Nokogiri::HTML(response.body).css("main section").map { |section| section.text.squish }
    expect(sections.size).to eq(3)
    expect(sections).to match([ /Deputados Maria Silva/, /Partidos ABC/, /Estados Pernambuco/ ])
    get account_path
    expect(response.body).to include(following_path)
    expect(response.body).not_to include("Pernambuco")

    delete follow_path, params: { alvo: "deputado", alvo_id: deputy.id }
    expect(Follow.count).to eq(2)
  end

  it "tags a followed deputy who is no longer in office, in alphabetical order" do
    sign_in_as("ana", follows_consent: "1")
    follow(create(:deputy, name: "Zeca Dias"))
    follow(create(:deputy, name: "ÁLVARO Reis", situation: "Fim de Mandato"))

    get following_path

    expect(response.body).to include(I18n.t("deputies.status.term_ended"))
    expect(response.body.index("ÁLVARO Reis")).to be < response.body.index("Zeca Dias")
  end

  it "keeps what was followed out of the redirect's log line" do
    sign_in_as("ana", follows_consent: "1")
    log = StringIO.new
    logger = ActiveSupport::Logger.new(log)
    Rails.logger.broadcast_to(logger)

    follow

    expect(log.string).to include("Redirected to [FILTERED]")
    expect(log.string).not_to include(deputy_path(deputy))
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end

  it "forgets an address to return to that would not fit in the session cookie" do
    get login_path(volta: "/#{'a' * 5000}")

    expect(response).to have_http_status(:ok)
  end

  it "keeps the pages about a person, and the sign-in page, out of search engines and the sitemap" do
    noindex = '<meta name="robots" content="noindex">'
    get login_path
    expect(response.body).to include(noindex)

    sign_in_as("ana")
    [ account_path, following_path, feed_path ].each do |path|
      get path
      expect(response.body).to include(noindex), path
    end

    expect(sitemap_files).not_to match(%r{/(conta|seguindo|seguir|novidades|entrar)})
  end

  it "shows nobody else's follows" do
    sign_in_as("ana", follows_consent: "1")
    follow
    post account_sign_out_path
    sign_in_as("bia", follows_consent: "1")

    get following_path
    expect(response.body).not_to include("Maria Silva")
    get deputy_path(deputy)
    expect(response.body).not_to include("Deixar de seguir")
  end

  it "deletes the follows when consent is withdrawn or the account deleted" do
    sign_in_as("ana", follows_consent: "1")
    follow
    post account_consent_path, params: { follows_consent: "0" }
    expect(Follow.count).to eq(0)

    follow(follows_consent: "1")
    delete account_path
    expect(Follow.count).to eq(0)
  end

  it "sets no cookie for a visitor on pages with a follow button, even with form protection on" do
    ActionController::Base.allow_forgery_protection = true
    [ deputy_path(deputy), party_path(create(:party)), state_path(create(:state)) ].each do |path|
      get path
      expect(response.headers["Set-Cookie"]).to be_blank, path
    end
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  it "keeps what is followed out of the logs, and needs a known target" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    expect(filter.filter("alvo" => "partido", "alvo_id" => "3").values).to eq(%w[[FILTERED] [FILTERED]])

    sign_in_as("ana")
    post follow_path, params: { alvo: "users", alvo_id: "1" }
    expect(response).to have_http_status(:not_found)
  end
end
