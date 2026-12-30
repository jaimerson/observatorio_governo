require "rails_helper"

RSpec.describe "Policies", type: :request do
  let(:lgpd) { Rails.configuration.x.lgpd }

  describe "privacy policy" do
    it "says where the data comes from, linking to the Câmara's open data, and who is responsible" do
      get privacy_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('href="https://dadosabertos.camara.leg.br/"', "Dados Abertos da Câmara dos Deputados")
      expect(response.body).to include(lgpd.controller_name, %(href="mailto:#{lgpd.contact_email}"), "LGPD", "Seus direitos")
      expect(response.body).to include("CPF") # we say we store it, and that it isn't shown
    end

    it "names the data protection officer only when there is one" do
      get privacy_path
      expect(response.body).not_to include("Encarregado")

      allow(lgpd).to receive(:dpo_name).and_return("Ana Encarregada")
      get privacy_path
      expect(response.body).to include("Encarregado pelo tratamento de dados pessoais: Ana Encarregada")
    end

    it "is available in English" do
      get privacy_path(locale: "en")

      expect(CGI.unescapeHTML(response.body)).to include("Privacy policy", "Where the deputies' data comes from", "https://dadosabertos.camara.leg.br/")
    end
  end

  describe "cookie policy" do
    it "lists every cookie the site can set" do
      get cookies_policy_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(CookieConsent::CONSENT_COOKIE.to_s, CookieConsent::LOCALE_COOKIE.to_s, "1 ano")
    end

    it "shows the current choice and lets the visitor change it" do
      get cookies_policy_path
      expect(response.body).to include("Você ainda não fez uma escolha.", "Aceitar o cookie de idioma")

      post consent_path, params: { choice: "declined" }
      get cookies_policy_path
      expect(response.body).to include("Você recusou o cookie opcional de idioma.")
    end

    it "is available in English" do
      get cookies_policy_path(locale: "en")

      expect(CGI.unescapeHTML(response.body)).to include("Cookie policy", "You haven't made a choice yet.")
    end
  end

  describe "terms of use" do
    it "says who runs the site and that who somebody follows is private" do
      get terms_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(lgpd.controller_name, %(href="mailto:#{lgpd.contact_email}"), "Termos de uso",
                                       "Nenhum outro usuário tem acesso", %(href="#{privacy_path}"))
    end

    it "follows the locale" do
      get terms_path(locale: "en")

      expect(CGI.unescapeHTML(response.body)).to include("Terms of use", "No other user has access to it", "Privacy policy")
      expect(response.body).not_to include("Termos de uso", "Nenhum outro usuário")
    end
  end

  it "links the terms from every page's footer" do
    get root_path

    expect(response.body).to include(%(href="#{terms_path}"))
  end

  it "links both policies and the preferences from every page's footer" do
    get root_path

    expect(response.body).to include(%(href="#{privacy_path}"), %(href="#{cookies_policy_path}"), "#preferencias")
  end

  describe "who runs the site (LGPD_* settings)" do
    let(:initializer) { Rails.root.join("config/initializers/lgpd.rb") }

    around do |example|
      saved = Rails.application.config.x.lgpd
      example.run
      Rails.application.config.x.lgpd = saved
    end

    def with_env(values)
      allow(ENV).to receive(:[]).and_call_original
      values.each { |key, value| allow(ENV).to receive(:[]).with(key).and_return(value) }
    end

    it "refuses to boot in production without a controller name and contact email" do
      allow(Rails.env).to receive(:production?).and_return(true)
      with_env("SECRET_KEY_BASE_DUMMY" => nil, "LGPD_CONTROLLER_NAME" => nil, "LGPD_CONTACT_EMAIL" => "")

      expect { load initializer }.to raise_error(/LGPD_CONTROLLER_NAME and LGPD_CONTACT_EMAIL/)
    end

    it "boots in production when they are set, and reads the optional officer" do
      allow(Rails.env).to receive(:production?).and_return(true)
      with_env("SECRET_KEY_BASE_DUMMY" => nil, "LGPD_CONTROLLER_NAME" => "Maria", "LGPD_CONTACT_EMAIL" => "m@example.org", "LGPD_DPO_NAME" => "João")

      load initializer

      expect(Rails.application.config.x.lgpd).to include(controller_name: "Maria", contact_email: "m@example.org", dpo_name: "João")
    end

    it "doesn't need them while building the image (SECRET_KEY_BASE_DUMMY)" do
      allow(Rails.env).to receive(:production?).and_return(true)
      with_env("SECRET_KEY_BASE_DUMMY" => "1", "LGPD_CONTROLLER_NAME" => nil, "LGPD_CONTACT_EMAIL" => nil)

      expect { load initializer }.not_to raise_error
    end
  end
end

RSpec.describe "News sources on the privacy policy", type: :request do
  it "names the enabled outlets" do
    get privacy_path

    expect(response.body).to include(*NewsSource.enabled.map { |source| ERB::Util.html_escape(source.name) })
  end
end
