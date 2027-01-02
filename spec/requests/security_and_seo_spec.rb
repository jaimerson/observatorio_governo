require "rails_helper"

RSpec.describe "Security headers, SEO tags and accessibility", type: :request do
  before { Rails.application.config.x.rate_limit_store.clear }

  describe "Content-Security-Policy" do
    it "allows only our own scripts and styles, with a nonce for the inline ones" do
      get root_path
      csp = response.headers["Content-Security-Policy"]

      expect(csp).to include("default-src 'none'", "frame-ancestors 'none'", "object-src 'none'")
      expect(csp).to match(%r{script-src 'self' https://www\.googletagmanager\.com 'nonce-[\w+/=]+'})
      expect(csp).to include("img-src 'self' data: https://www.camara.leg.br")
    NewsSource.all.flat_map(&:image_hosts).each { |host| expect(csp[/img-src[^;]*/]).to include("https://#{host}") }
      expect(csp).not_to include("unsafe-inline", "unsafe-eval")
      nonce = csp[/script-src [^;]*'nonce-([^']+)'/, 1]
      expect(response.body).to include(%(nonce="#{nonce}"))
    end

    it "uses a new nonce on every request" do
      nonces = 2.times.map { get(root_path) && response.headers["Content-Security-Policy"][/nonce-([^']+)/, 1] }
      expect(nonces.uniq.size).to eq(2)
    end

    it "disables browser features we don't use" do
      get root_path
      expect(response.headers["Permissions-Policy"]).to include("camera=()", "geolocation=()")
    end

    it "sets no cookie" do
      get root_path
      expect(response.headers["Set-Cookie"]).to be_nil
    end
  end

  describe "SEO tags" do
    let(:body) { CGI.unescapeHTML(response.body) }

    it "has a canonical URL, language alternates and link-preview tags" do
      get root_path

      expect(body).to include('<link rel="canonical" href="http://www.example.com/">')
      expect(body).to include('hreflang="pt-BR" href="http://www.example.com/"', 'hreflang="en" href="http://www.example.com/?locale=en"', 'hreflang="x-default" href="http://www.example.com/"')
      expect(body).to include('property="og:title"', 'property="og:image" content="http://www.example.com/og-image.png"', 'name="twitter:card"')
      expect(body.scan('name="description"').size).to eq(1)
    end

    it "keeps the language in the English canonical URL and drops parameters that don't change the page" do
      get deputies_path(locale: "en", utm_source: "x", partido: "PT", q: "silva")

      expect(body).to include('<link rel="canonical" href="http://www.example.com/deputados?locale=en&partido=PT">')
    end

    it "describes a deputy and previews with their photo" do
      deputy = create(:deputy, name: "Ana Lima", photo_url: "https://www.camara.leg.br/internet/deputado/bandep/1.jpg")
      get deputy_path(deputy)

      expect(body).to include('property="og:type" content="profile"', 'property="og:image" content="https://www.camara.leg.br/internet/deputado/bandep/1.jpg"')
      expect(body).to include("Ana Lima (")
    end

    it "leaves error pages without canonical tags" do
      config = Rails.application.env_config
      saved = config.slice("action_dispatch.show_exceptions", "action_dispatch.show_detailed_exceptions")
      config["action_dispatch.show_exceptions"] = :all
      config["action_dispatch.show_detailed_exceptions"] = false
      get "/nao-existe"
      config.merge!(saved)

      expect(response.body).not_to include('rel="canonical"')
    end
  end

  describe "accessibility basics" do
    it "has a skip link to the main landmark" do
      get root_path

      expect(response.body).to include('href="#main"', "Ir para o conteúdo", '<main id="main"')
    end

    it "translates the skip link" do
      get root_path(locale: "en")
      expect(response.body).to include("Skip to content")
    end
  end

  describe "rate limiting" do
    it "answers 429 with Retry-After to a client that hammers the autocomplete" do
      60.times { get suggestions_deputies_path(q: "ana") }
      expect(response).to have_http_status(:ok)

      get suggestions_deputies_path(q: "ana")
      expect(response).to have_http_status(:too_many_requests)
      expect(response.headers["Retry-After"]).to eq("60")
    end

    it "shows a styled page when a person hits the page limit" do
      120.times { get deputies_path }
      get deputies_path

      expect(response).to have_http_status(:too_many_requests)
      expect(response.body).to include("Muitas requisições", "Voltar ao início")
      expect(response.headers["X-Robots-Tag"]).to eq("noindex")
    end

    it "counts each client separately" do
      60.times { get suggestions_deputies_path(q: "ana") }
      get suggestions_deputies_path(q: "ana"), headers: { "REMOTE_ADDR" => "203.0.113.9" }

      expect(response).to have_http_status(:ok)
    end
  end

  it "discloses the error monitoring service on the privacy page" do
    get privacy_path
    expect(response.body).to include("Sentry")
  end
end
