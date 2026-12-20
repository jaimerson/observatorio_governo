require "rails_helper"

RSpec.describe "Cookie consent", type: :request do
  def set_cookies = Array(response.headers["Set-Cookie"]).join("\n")

  it "sets no cookie at all before the visitor chooses, and shows the banner" do
    get root_path
    get deputies_path
    get privacy_path

    expect(set_cookies).to eq("")
    expect(response.body).to include('aria-label="Aviso de cookies"', "Aceitar", "Recusar")
  end

  it "doesn't create a session cookie when browsing or searching" do
    create(:deputy, name: "Maria Silva")

    get deputies_path(q: "maria")
    get deputy_path(Deputy.last)

    expect(set_cookies).to eq("")
  end

  it "remembers acceptance in a cookie and hides the banner afterwards" do
    post consent_path, params: { choice: "accepted" }

    expect(response).to have_http_status(:see_other)
    expect(set_cookies).to include("cookie_consent=accepted", "httponly", "samesite=lax", "expires=")
    follow_redirect!
    expect(response.body).not_to include('aria-label="Aviso de cookies"')
  end

  it "remembers declining and doesn't ask again" do
    post consent_path, params: { choice: "declined" }
    get root_path

    expect(response.body).not_to include('aria-label="Aviso de cookies"')
    expect(cookies[:cookie_consent]).to eq("declined")
  end

  it "rejects unknown choices" do
    post consent_path, params: { choice: "everything" }

    expect(response).to have_http_status(:unprocessable_content)
    expect(set_cookies).to eq("")
  end

  it "goes back to the page the visitor was on, but never to another site" do
    post consent_path, params: { choice: "accepted" }, headers: { "Referer" => "http://www.example.com/deputados?uf=SP" }
    expect(response).to redirect_to("/deputados?uf=SP")

    post consent_path, params: { choice: "accepted" }, headers: { "Referer" => "https://evil.example/phish" }
    expect(response).to redirect_to(root_path)
  end

  describe "language preference" do
    it "is not saved without consent: it lives in the URL only" do
      get root_path(locale: "en")

      expect(set_cookies).to eq("")
      expect(response.body).to include('href="/deputados?locale=en"', 'name="locale" value="en"')
    end

    it "is saved in a cookie once cookies are accepted, and then applies without a parameter" do
      post consent_path, params: { choice: "accepted" }
      get root_path(locale: "en")

      expect(set_cookies).to include("locale=en")

      get deputies_path
      expect(response.body).to include('lang="en"', "Deputies")
      expect(response.body).to include('href="/"')                     # links don't need the parameter any more (the logo)
      expect(response.body).not_to include('href="/?locale=en"')
      expect(response.body).not_to include('name="locale" value="en"') # nor does the search form
    end

    it "can be switched back explicitly, which updates the cookie" do
      post consent_path, params: { choice: "accepted" }
      get root_path(locale: "en")
      get root_path(locale: "pt-BR")

      expect(set_cookies).to include("locale=pt-BR")
      expect(response.body).to include('lang="pt-BR"')
    end

    it "is forgotten when cookies are declined afterwards" do
      post consent_path, params: { choice: "accepted" }
      get root_path(locale: "en")
      post consent_path, params: { choice: "declined" }

      get root_path
      expect(response.body).to include('lang="pt-BR"')
      expect(cookies[:locale]).to be_blank
    end

    it "ignores a language cookie that wasn't consented to or isn't supported" do
      cookies[:locale] = "en"
      get root_path
      expect(response.body).to include('lang="pt-BR"')

      post consent_path, params: { choice: "accepted" }
      cookies[:locale] = "xx"
      get root_path
      expect(response.body).to include('lang="pt-BR"')
    end
  end
end
