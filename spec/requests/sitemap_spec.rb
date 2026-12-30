require "rails_helper"

RSpec.describe "sitemap.xml and robots.txt", type: :request do
  describe "sitemap" do
    let!(:deputy) { create(:deputy, name: "Maria & Silva") }
    let(:ns) { { "s" => "http://www.sitemaps.org/schemas/sitemap/0.9" } }
    let(:host) { "http://www.example.com" }

    def doc = Nokogiri::XML(response.body)
    def locs(xpath = "//s:url/s:loc") = doc.xpath(xpath, ns).map(&:text)

    def deputy_locs
      get "/sitemaps/deputados-1.xml"
      locs
    end

    it "is an index of the files, with absolute URLs" do
      get "/sitemap.xml"

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("application/xml")
      expect(doc.errors).to be_empty
      expect(doc.root.name).to eq("sitemapindex")
      expect(locs("//s:sitemap/s:loc")).to eq(%w[paginas partidos deputados-1].map { |f| "#{host}/sitemaps/#{f}.xml" })
    end

    it "lists every page once per language" do
      get "/sitemaps/paginas.xml"

      expect(locs).to include("#{host}/", "#{host}/?locale=en", "#{host}/deputados", "#{host}/deputados?locale=en",
                              "#{host}/politica-de-privacidade", "#{host}/politica-de-cookies?locale=en")
      expect(deputy_locs).to include("#{host}#{deputy_path(deputy)}", "#{host}#{deputy_path(deputy)}?locale=en")
    end

    it "splits the deputies' pages into as many files as they take" do
      create_list(:deputy, 2)
      stub_const("SitemapEntries::PER_FILE", 2)

      get "/sitemap.xml"
      expect(locs("//s:sitemap/s:loc").grep(/deputados/)).to eq((1..2).map { |n| "#{host}/sitemaps/deputados-#{n}.xml" })

      first = deputy_locs
      get "/sitemaps/deputados-2.xml"
      expect(first.size).to eq(4)
      expect(locs.size).to eq(2)
      expect(first & locs).to be_empty

      get "/sitemaps/deputados-3.xml"
      expect(response).to have_http_status(:not_found)
    end

    it "dates deputy URLs, and holds nothing a browser would render instead of showing the XML tree" do
      get "/sitemaps/deputados-1.xml"

      url = doc.at_xpath("//s:url[s:loc='#{host}#{deputy_path(deputy)}']", ns)
      expect(Time.zone.parse(url.at_xpath("s:lastmod", ns).text)).to be_within(1.second).of(deputy.updated_at)
      expect(doc.collect_namespaces.values).to eq([ ns["s"] ])
    end

    it "lists a deputy's bills and spending pages only once there is something on them" do
      expect(deputy_locs.grep(/projetos|gastos/)).to be_empty

      bill = create(:proposition, type_code: "PL")
      deputy.proposition_authorships.create!(proposition: bill)
      create(:proposition, type_code: "REQ").tap { |other| deputy.proposition_authorships.create!(proposition: other) }
      create(:expense_month, deputy: deputy, year: 2026, month: 12, fetched_at: Time.current)
      other = create(:deputy, name: "Sem Dados")
      create(:expense_month, deputy: other, year: 2026, month: 12, fetched_at: nil) # still loading

      expect(deputy_locs).to include("#{host}#{deputy_projects_path(deputy)}", "#{host}#{deputy_expenses_path(deputy)}")
      expect(deputy_locs.grep(/#{other.id}-sem-dados\/(projetos|gastos)/)).to be_empty
    end

    it "is XML documents that the browser can show: right type, and no CSP to break its viewer" do
      %w[/sitemap.xml /sitemaps/paginas.xml /sitemaps/partidos.xml /sitemaps/deputados-1.xml].each do |path|
        get path

        expect(response.headers["Content-Type"]).to eq("application/xml; charset=utf-8"), path
        expect(response.headers["Content-Security-Policy"]).to be_nil, path
      end
    end

    it "builds a file of deputy entries with a single query" do
      create_list(:deputy, 3)
      queries = []
      callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" }

      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") { SitemapEntries.call }

      expect(queries.size).to eq(1)
    end

    it "never lists search results, suggestions or the consent endpoint" do
      expect(sitemap_files).not_to match(/sugestoes|consentimento|\?q=/)
    end

    it "is cacheable and answers conditional requests with 304" do
      get "/sitemaps/deputados-1.xml"
      expect(response.headers["Cache-Control"]).to include("public", "max-age=43200")

      get "/sitemaps/deputados-1.xml", headers: { "If-Modified-Since" => response.headers["Last-Modified"] }
      expect(response).to have_http_status(:not_modified)
    end

    it "includes new deputies after a refresh" do
      deputy_locs
      create(:deputy, name: "Novo Deputado").touch

      expect(deputy_locs.join).to include("novo-deputado")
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
