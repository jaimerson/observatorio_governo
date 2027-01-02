require "rails_helper"

RSpec.describe "Error pages", type: :request do
  # Request specs show Rails' debug page by default; behave like production instead.
  around do |example|
    config = Rails.application.env_config
    saved = config.slice("action_dispatch.show_exceptions", "action_dispatch.show_detailed_exceptions")
    config["action_dispatch.show_exceptions"] = :all
    config["action_dispatch.show_detailed_exceptions"] = false
    example.run
    config.merge!(saved)
  end

  it "renders an unknown URL as a 404 in the site's layout" do
    get "/nao-existe"

    expect(response).to have_http_status(:not_found)
    expect(response.body).to include("Página não encontrada", "Voltar ao início", "Buscar deputados")
    expect(response.body).to include("<header", "<footer", "Política de privacidade") # same styling and chrome as the rest
    expect(response.body).to include('<meta name="robots" content="noindex">')
    expect(response.headers["X-Robots-Tag"]).to eq("noindex")
  end

  it "renders a missing deputy as a 404" do
    get deputy_path("999999-ninguem")

    expect(response).to have_http_status(:not_found)
    expect(response.body).to include("Página não encontrada")
  end

  it "is translated" do
    get "/nao-existe", params: { locale: "en" }

    expect(response.body).to include("Page not found", "Back to the home page")
  end

  {
    ActionController::BadRequest => [ 400, "Requisição inválida" ],
    ActionController::InvalidAuthenticityToken => [ 422, "Não foi possível processar o pedido" ],
    RuntimeError => [ 500, "Algo deu errado do nosso lado" ]
  }.each do |error, (code, title)|
    it "renders #{error} as a #{code} page" do
      allow_any_instance_of(DeputiesController).to receive(:index).and_raise(error, "boom")

      get deputies_path

      expect(response).to have_http_status(code)
      expect(response.body).to include(title, "<footer")
    end
  end

  it "renders the HTML page whatever format was asked for, such as a missing stylesheet" do
    allow(IssueReporter).to receive(:error)

    [ "/nao-existe.css", "/nao-existe.js", "/nao-existe.png", "/nao-existe.json", "/nao-existe.xyz" ].each do |path|
      get path

      expect(response).to have_http_status(:not_found), path
      expect(response.media_type).to eq("text/html"), path
      expect(response.body).to include("Página não encontrada"), path
    end
    expect(IssueReporter).not_to have_received(:error)
  end

  it "doesn't leak the exception details" do
    allow_any_instance_of(DeputiesController).to receive(:index).and_raise("secret detail")

    get deputies_path

    expect(response.body).not_to include("secret detail", "RuntimeError")
  end

  it "doesn't treat other codes as error pages" do
    get "/418"

    expect(response).to have_http_status(:not_found)
  end

  it "answers the error routes themselves with the right status (no static file shadows them)" do
    [ 400, 404, 422 ].each do |code|
      get "/#{code}"
      expect(response).to have_http_status(code)
    end
  end

  it "falls back to the static 500 page if the error page itself fails to render" do
    allow_any_instance_of(DeputiesController).to receive(:index).and_raise("boom")
    allow_any_instance_of(CookieConsent).to receive(:undecided?).and_raise("layout is broken too")

    get deputies_path

    expect(response).to have_http_status(:internal_server_error)
    expect(response.body).to include("Algo deu errado do nosso lado", "<style>")
    expect(response.body).not_to include("layout is broken too")
  end

  it "reports which address failed, without what was searched for or anything else about the visitor" do
    allow(IssueReporter).to receive(:error)
    allow_any_instance_of(DeputiesController).to receive(:index).and_raise("boom")
    allow_any_instance_of(CookieConsent).to receive(:undecided?).and_raise("layout is broken too")

    get "/deputados", params: { locale: "en", pagina: "2", q: "maria", uf: "someone@example.com", token: "abc" }

    expect(IssueReporter).to have_received(:error)
      .with(anything, fingerprint: "error-page", url: "/deputados?locale=en&pagina=2")
  end

  it "masks e-mail addresses in the reported path" do
    allow(IssueReporter).to receive(:error)
    allow_any_instance_of(CookieConsent).to receive(:undecided?).and_raise("layout is broken")

    get "/nao-existe/someone%40example.com"

    expect(IssueReporter).to have_received(:error).with(anything, fingerprint: "error-page", url: "/nao-existe/[email]")
  end

  it "has a styled static page for unsupported browsers" do
    expect(Rails.public_path.join("406-unsupported-browser.html").read).to include("Navegador não suportado", "<style>")
  end
end
