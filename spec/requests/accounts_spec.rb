require "rails_helper"

RSpec.describe "Accounts", type: :request do
  include ActiveJob::TestHelper
  include ActiveSupport::Testing::TimeHelpers

  before do
    Rails.application.config.x.rate_limit_store.clear
    ActionMailer::Base.deliveries.clear
  end

  def mail = ActionMailer::Base.deliveries.last
  def code_in_mail = mail.text_part.decoded[/^\d{6}$/]
  def set_cookies = Array(response.headers["Set-Cookie"]).join("\n")

  def request_code(email, **params)
    perform_enqueued_jobs { post login_path, params: { email: email, **params } }
  end

  def sign_up(email = "maria@example.com", **params)
    request_code(email, signup: "1", full_name: "Maria Teste", **params)
    post login_code_path, params: { code: code_in_mail }
  end

  describe "by e-mail" do
    it "creates the user only once the code is confirmed, and signs them in" do
      request_code("Maria@Example.com", signup: "1", full_name: "Maria Teste")
      expect(User.count).to eq(0)

      post login_code_path, params: { code: code_in_mail }

      expect(response).to redirect_to(account_path)
      expect(User.sole).to have_attributes(email: "maria@example.com", name: "Maria Teste", follows_consented_at: nil)
      expect(set_cookies).to include("login=", "httponly", "samesite=lax", "expires=")
      expect(LoginCode.count).to eq(0)
      follow_redirect!
      expect(response.body).to include("Maria Teste")
      expect(response.headers["Cache-Control"]).to include("no-store")
    end

    it "records the follows consent and its text version only when the box is ticked" do
      sign_up(follows_consent: "1")

      expect(User.sole).to have_attributes(follows_consented_at: be_present,
                                           follows_consent_version: User::FOLLOWS_CONSENT_VERSION)
    end

    it "never ticks the consent box for the visitor" do
      get login_path

      expect(response.body).to include('name="follows_consent"')
      expect(response.body).not_to match(/name="follows_consent"[^>]*checked/)
    end

    it "answers the same whether or not the account exists, and mails no code to an unknown address" do
      User.create!(name: "Ana", email: "ana@example.com")

      request_code("ana@example.com")
      known = [ response.status, response.location ]
      expect(code_in_mail).to be_present
      request_code("ninguem@example.com")

      expect([ response.status, response.location ]).to eq(known)
      expect(code_in_mail).to be_nil
      expect(mail.to).to eq([ "ninguem@example.com" ])
      expect(LoginCode.where(email: "ninguem@example.com")).to be_empty
    end

    it "keeps neither the code nor the address in the job or in plain text" do
      post login_path, params: { email: "maria@example.com", signup: "1", full_name: "Maria Teste" }

      expect(enqueued_jobs.sole["arguments"]).to eq([ LoginCode.sole.id, "pt-BR" ])
      raw = LoginCode.connection.select_one("SELECT email, name FROM login_codes")
      expect(raw.values.join).not_to include("maria", "Maria")

      perform_enqueued_jobs
      expect(LoginCode.sole.code_digest).not_to include(code_in_mail)
    end

    it "keeps leading zeros" do
      allow(SecureRandom).to receive(:random_number).and_call_original
      allow(SecureRandom).to receive(:random_number).with(1_000_000).and_return(42)

      sign_up

      expect(code_in_mail).to eq("000042")
      expect(User.count).to eq(1)
    end

    it "gives up on a code after 5 wrong tries" do
      request_code("maria@example.com", signup: "1", full_name: "Maria")
      right = code_in_mail
      wrong = right == "111111" ? "222222" : "111111"
      5.times { post login_code_path, params: { code: wrong } }

      post login_code_path, params: { code: right }

      expect(response).to redirect_to(login_code_path(erro: "codigo"))
      expect(User.count).to eq(0)
    end

    it "expires codes after 10 minutes and purges what was pending" do
      request_code("maria@example.com", signup: "1", full_name: "Maria")

      travel 11.minutes do
        post login_code_path, params: { code: code_in_mail }
        expect(User.count).to eq(0)
        PurgeLoginCodesJob.perform_now
        expect(LoginCode.count).to eq(0)
      end
    end

    it "cancels the old code when a new one is asked for, and uses a code once" do
      request_code("maria@example.com", signup: "1", full_name: "Maria")
      old = code_in_mail
      request_code("maria@example.com", signup: "1", full_name: "Maria")
      new = code_in_mail

      post login_code_path, params: { code: old } if old != new
      expect(User.count).to eq(0)
      post login_code_path, params: { code: new }
      expect(User.count).to eq(1)
      expect(LoginCode.redeem("maria@example.com", new)).to be_nil
    end

    it "limits how many codes one address can be sent" do
      6.times { post login_path, params: { email: "maria@example.com" } }

      expect(response).to redirect_to(login_path(erro: "muitas"))
      expect(enqueued_jobs.size).to eq(5)
    end

    it "asks for a name to sign up and a plausible address" do
      post login_path, params: { email: "maria@example.com", signup: "1", full_name: " " }
      expect(response).to redirect_to(login_path(erro: "dados"))
      post login_path, params: { email: "not-an-address" }
      expect(response).to redirect_to(login_path(erro: "dados"))
      expect(LoginCode.count).to eq(0)
    end

    it "offers nothing when no mail server is configured in production" do
      allow(AuthSettings).to receive(:email?).and_return(false)

      get root_path
      expect(response.body).not_to include(%(href="#{login_path}"))
      post login_path, params: { email: "maria@example.com" }
      expect(response).to have_http_status(:not_found)
    end
  end

  describe "with Google" do
    def mock_google(email: "maria@example.com", verified: true, uid: "g-1")
      OmniAuth.config.mock_auth[:google_oauth2] = OmniAuth::AuthHash.new(
        provider: "google_oauth2", uid: uid, info: { name: "Maria Google", email: email, email_verified: verified },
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

    it "creates the user on success and finds them again, keeping no Google token" do
      mock_google
      2.times { sign_in_with_google }

      expect(User.sole).to have_attributes(email: "maria@example.com", name: "Maria Google", google_uid: "g-1",
                                           follows_consented_at: nil)
      expect(User.connection.select_one("SELECT * FROM users").values.join(" ")).not_to include("google-token")
    end

    it "takes the consent box along" do
      mock_google
      sign_in_with_google(follows_consent: "1")

      expect(User.sole.follows_consent?).to be(true)
    end

    it "is the same account as the e-mail sign-up of that address" do
      sign_up
      mock_google
      sign_in_with_google

      expect(User.sole).to have_attributes(name: "Maria Teste", google_uid: "g-1")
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
  end

  describe "signed in" do
    before { sign_up(follows_consent: "1") }

    it "stores the session token encrypted" do
      expect(User.connection.select_value("SELECT token FROM users")).not_to include(User.sole.token)
    end

    it "signs out, and the old cookie stops working" do
      stolen = cookies["login"]

      post account_sign_out_path
      cookies["login"] = stolen
      get account_path

      expect(response).to redirect_to(login_path)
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

    post login_path, params: { email: "maria@example.com" }
    expect(response).to have_http_status(:unprocessable_content)
    post "/auth/google_oauth2"
    expect(response.location.to_s).not_to include("accounts.google.com")
    expect(LoginCode.count).to eq(0)
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  it "has no sample-user sign in outside development" do
    expect { Rails.application.routes.recognize_path("/dev/entrar", method: :post) }
      .to raise_error(ActionController::RoutingError)
    expect(defined?(DevSessionsController)).to be_nil
  end
end
