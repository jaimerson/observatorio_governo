require "rails_helper"

RSpec.describe "sitemap.xml and robots.txt", type: :request do
  describe "sitemap" do
    let!(:deputy) { create(:deputy, name: "Maria & Silva") }
    def doc = Nokogiri::XML(response.body)
    let(:ns) { { "s" => "http://www.sitemaps.org/schemas/sitemap/0.9", "x" => "http://www.w3.org/1999/xhtml" } }

    it "is valid XML listing the pages and every deputy, with absolute URLs" do
      get "/sitemap.xml"

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("application/xml")
      expect(doc.errors).to be_empty
      locs = doc.xpath("//s:url/s:loc", ns).map(&:text)
      expect(locs).to include("http://www.example.com/", "http://www.example.com/deputados",
                              "http://www.example.com/politica-de-privacidade", "http://www.example.com/politica-de-cookies",
                              "http://www.example.com#{deputy_path(deputy)}")
      expect(locs).to all(start_with("http://"))
    end

    it "gives each URL its Portuguese and English alternates and a lastmod for deputies" do
      get "/sitemap.xml"

      url = doc.at_xpath("//s:url[s:loc='http://www.example.com#{deputy_path(deputy)}']", ns)
      links = url.xpath("x:link", ns).to_h { |l| [ l["hreflang"], l["href"] ] }
      expect(links).to eq("pt-BR" => "http://www.example.com#{deputy_path(deputy)}",
                          "en" => "http://www.example.com#{deputy_path(deputy)}?locale=en",
                          "x-default" => "http://www.example.com#{deputy_path(deputy)}")
      expect(Time.zone.parse(url.at_xpath("s:lastmod", ns).text)).to be_within(1.second).of(deputy.updated_at)
    end

    it "lists a deputy's bills and spending pages only once there is something on them" do
      get "/sitemap.xml"
      expect(doc.xpath("//s:url/s:loc", ns).map(&:text).grep(/projetos|gastos/)).to be_empty

      bill = create(:proposition, type_code: "PL")
      deputy.proposition_authorships.create!(proposition: bill)
      create(:proposition, type_code: "REQ").tap { |other| deputy.proposition_authorships.create!(proposition: other) }
      create(:expense_month, deputy: deputy, year: 2026, month: 12, fetched_at: Time.current)
      other = create(:deputy, name: "Sem Dados")
      create(:expense_month, deputy: other, year: 2026, month: 12, fetched_at: nil) # still loading

      get "/sitemap.xml", headers: { "If-Modified-Since" => 1.year.ago.httpdate }
      locs = doc.xpath("//s:url/s:loc", ns).map(&:text)

      expect(locs).to include("http://www.example.com#{deputy_projects_path(deputy)}", "http://www.example.com#{deputy_expenses_path(deputy)}")
      expect(locs.grep(/#{other.id}-sem-dados\/(projetos|gastos)/)).to be_empty
    end

    it "is an XML document that the browser can show: right type, and no CSP to break its viewer" do
      get "/sitemap.xml"

      expect(response.headers["Content-Type"]).to eq("application/xml; charset=utf-8")
      expect(response.headers["Content-Security-Policy"]).to be_nil
    end

    it "builds the deputy entries with a single query" do
      create_list(:deputy, 3)
      queries = []
      callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" }

      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { SitemapEntries.call }

      expect(queries.size).to eq(1)
    end

    it "never lists search results, suggestions or the consent endpoint" do
      get "/sitemap.xml"

      expect(response.body).not_to match(/sugestoes|consentimento|\?q=/)
    end

    it "is cacheable and answers conditional requests with 304" do
      get "/sitemap.xml"
      expect(response.headers["Cache-Control"]).to include("public", "max-age=43200")

      get "/sitemap.xml", headers: { "If-Modified-Since" => response.headers["Last-Modified"] }
      expect(response).to have_http_status(:not_modified)
    end

    it "includes new deputies after a refresh" do
      get "/sitemap.xml"
      create(:deputy, name: "Novo Deputado").touch

      get "/sitemap.xml"

      expect(response.body).to include("novo-deputado")
    end
  end

  describe "robots.txt" do
    it "allows crawling, keeps search and fragments out, and points to the sitemap" do
      get "/robots.txt"

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("text/plain")
      expect(response.body).to include("User-agent: *", "Allow: /", "Disallow: /*?*q=", "Disallow: /deputados/sugestoes",
                                       "Disallow: /consentimento", "Sitemap: http://www.example.com/sitemap.xml")
    end

    it "is not shadowed by a static file" do
      expect(Rails.public_path.join("robots.txt")).not_to exist
    end
  end
end
