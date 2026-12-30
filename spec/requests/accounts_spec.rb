require "rails_helper"

RSpec.describe "Accounts", type: :request do
  include ActiveSupport::Testing::TimeHelpers

  def set_cookies = Array(response.headers["Set-Cookie"]).join("\n")

  def mock_google(email: "maria@example.com", verified: true, uid: "g-1", name: "Maria Teste")
    OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
      provider: "google_oauth2", uid: uid, info: { name: name, email: email, email_verified: verified },
      credentials: { token: "google-token-not-stored" }
    )
  end

  def sign_in_with_google(**params)
    post "/auth/google_oauth2", params: params
    follow_redirect! while response.location.to_s.include?("/auth/")
  end

  around do |example|
    OmniAuth.config.test_mode = true
    example.run
    OmniAuth.config.mock_auth.clear
    OmniAuth.config.test_mode = false
  end

  describe "the sign-in page" do
    before { allow(AuthSettings).to receive(:google?).and_return(true) }

    it "offers Google, with the consent box never ticked for the visitor" do
      get login_path

      expect(response.body).to include('action="/auth/google_oauth2"', 'name="follows_consent"')
      expect(response.body).not_to match(/name="follows_consent"[^>]*checked/)
      expect(response.headers["Cache-Control"]).to include("no-store")
    end

    it "is linked from the header" do
      get root_path

      expect(response.body).to include(%(href="#{login_path}"))
    end
  end

  it "shows no button or link while Google is not configured" do
    get root_path
    expect(response.body).not_to include(%(href="#{login_path}"))

    get login_path
    expect(response.body).to include("O login ainda não está disponível.")
    expect(response.body).not_to include("google_oauth2")
  end

  describe "with Google" do
    it "creates the user only on success, and signs them in with our own session, keeping no Google token" do
      mock_google(email: "Maria@Example.com")
      sign_in_with_google

      expect(response).to redirect_to(account_path)
      expect(User.sole).to have_attributes(email: "maria@example.com", name: "Maria Teste", google_uid: "g-1",
                                           follows_consented_at: nil)
      expect(set_cookies).to include("login=", "httponly", "samesite=lax", "expires=")
      rows = %w[users user_sessions].flat_map { |t| User.connection.select_one("SELECT * FROM #{t}").values }.join(" ")
      expect(rows).not_to include("google-token")
      expect(UserSession.sole.token_digest).to match(/\A\h{64}\z/)
    end

    it "records the consent and its text version when the box is ticked at sign-up" do
      mock_google
      sign_in_with_google(follows_consent: "1")

      expect(User.sole).to have_attributes(follows_consented_at: be_present,
                                           follows_consent_version: User::FOLLOWS_CONSENT_VERSION)
    end

    it "leaves an existing account's consent alone when its owner just signs in" do
      mock_google
      sign_in_with_google
      sign_in_with_google(follows_consent: "1")
      expect(User.sole.follows_consent?).to be(false)

      User.sole.give_follows_consent!
      sign_in_with_google
      expect(User.sole.follows_consent?).to be(true)
    end

    it "does not trust a consent parameter on the way back" do
      mock_google
      get "/auth/google_oauth2/callback", params: { follows_consent: "1" }

      expect(User.sole.follows_consent?).to be(false)
    end

    it "recognises the account by Google's id when the address changes" do
      mock_google
      sign_in_with_google
      mock_google(email: "new@example.com", name: "Maria Nova")
      sign_in_with_google

      expect(User.sole).to have_attributes(email: "new@example.com", name: "Maria Nova")
    end

    it "never gives an account to another Google user who now has its address" do
      mock_google
      sign_in_with_google
      post account_sign_out_path
      mock_google(uid: "g-2")
      sign_in_with_google

      expect(response).to redirect_to(login_path(erro: "google"))
      expect(User.sole.google_uid).to eq("g-1")
      expect(cookies["login"]).to be_blank
    end

    it "refuses an unverified address" do
      mock_google(verified: false)
      sign_in_with_google

      expect(response).to redirect_to(login_path(erro: "google"))
      expect(User.count).to eq(0)
    end

    it "goes back to the sign-in page when Google says no" do
      OmniAuth.config.mock_auth[:google_oauth2] = :access_denied
      sign_in_with_google

      expect(response.location).to end_with(login_path(erro: "google"))
    end

    it "starts only from a POST" do
      get "/auth/google_oauth2"

      expect(response).not_to have_http_status(:found)
      expect(User.count).to eq(0)
    end
  end

  describe "signed in" do
    before do
      mock_google
      sign_in_with_google(follows_consent: "1")
    end

    it "shows the account" do
      get account_path

      expect(response.body).to include("Maria Teste", "maria@example.com", 'content="no-cache"')
      expect(response.headers["Cache-Control"]).to include("no-store")
    end

    it "signs out, and the old cookie stops working" do
      stolen = cookies["login"]

      post account_sign_out_path
      cookies["login"] = stolen
      get account_path

      expect(response).to redirect_to(login_path)
    end

    it "has a menu in the header, with the initials, the account and sign out" do
      get root_path

      expect(response.body).to include(">MT<", %(href="#{account_path}"), %(action="#{account_sign_out_path}"))
    end

    def other_device(user = User.sole) = UserSession.start!(user, user_agent: "Mozilla/5.0 (Android) Firefox/1").first

    it "signs out this device only" do
      other = other_device

      post account_sign_out_path

      expect(UserSession.all).to eq([ other ])
    end

    it "lists the devices, and signs out of one" do
      other = other_device
      get account_path
      expect(response.body).to include("Firefox · Android", "Este dispositivo", account_device_path(other))

      delete account_device_path(other)

      expect(response).to redirect_to(account_path)
      expect(UserSession.count).to eq(1)
      get account_path
      expect(response).to have_http_status(:ok)
    end

    it "signs out when the device removed is this one" do
      delete account_device_path(UserSession.sole)

      expect(response).to redirect_to(root_path)
      expect(UserSession.count).to eq(0)
    end

    it "signs out of all the other devices" do
      2.times { other_device }
      current = UserSession.order(:id).first

      delete account_devices_path

      expect(UserSession.all).to eq([ current ])
    end

    it "cannot sign out somebody else's device" do
      theirs = other_device(User.create!(name: "Outra", email: "outra@example.com"))

      delete account_device_path(theirs)

      expect(response).to have_http_status(:not_found)
      expect(UserSession.exists?(theirs.id)).to be(true)
    end

    it "removes the sessions with the account" do
      other_device

      delete account_path

      expect(UserSession.count).to eq(0)
    end

    it "expires the login after 30 days" do
      travel 31.days do
        get account_path

        expect(response).to redirect_to(login_path)
      end
    end

    it "withdraws and gives the follows consent" do
      post account_consent_path, params: { follows_consent: "0" }
      expect(User.sole.follows_consent?).to be(false)

      post account_consent_path, params: { follows_consent: "1" }
      expect(User.sole.follows_consent?).to be(true)
    end

    it "deletes the account" do
      delete account_path

      expect(User.count).to eq(0)
      get account_path
      expect(response).to redirect_to(login_path)
    end
  end

  it "sets no cookie on public pages even with form protection on, as in production" do
    allow(AuthSettings).to receive(:google?).and_return(true)
    ActionController::Base.allow_forgery_protection = true
    create(:deputy, name: "Maria")

    [ root_path, deputies_path, deputy_path(Deputy.last), privacy_path, cookies_policy_path ].each do |path|
      get path
      expect(set_cookies).to eq(""), path
    end
    expect(response.body).to include('data-turbo-prefetch="false"')
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  it "has no account page without signing in" do
    get account_path

    expect(response).to redirect_to(login_path)
  end

  it "protects the forms against forgery" do
    ActionController::Base.allow_forgery_protection = true

    mock_google
    OmniAuth.config.test_mode = false
    post "/auth/google_oauth2"
    expect(response.location.to_s).not_to include("accounts.google.com")
    post account_sign_out_path
    expect(response).to have_http_status(:unprocessable_content)
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  it "has no sample-user sign in outside development" do
    expect { Rails.application.routes.recognize_path("/dev/entrar", method: :post) }
      .to raise_error(ActionController::RoutingError)
    expect(defined?(DevSessionsController)).to be_nil
  end
end

RSpec.describe "Policies with both accounts and analytics", type: :request do
  around do |example|
    config = Rails.application.config.x.analytics
    config.measurement_id = "G-TEST123"
    example.run
  ensure
    config.measurement_id = nil
  end

  %w[pt-BR en].each do |locale|
    it "lists the login cookies and the Analytics ones, and describes both (#{locale})" do
      get cookies_policy_path(locale: locale)
      expect(response.body).to include(">login<", ">signin<", ">_ga<", ">_ga_TEST123<")

      get privacy_path(locale: locale)
      body = CGI.unescapeHTML(response.body)
      expect(body).to include(I18n.t("legal.privacy.accounts.what", locale: locale), "Google Analytics",
                              I18n.t("legal.privacy.visitors.body", locale: locale))
      expect(body).to include(locale == "en" ? "adds the login cookies" : "acrescenta os cookies do login")
    end
  end
end
