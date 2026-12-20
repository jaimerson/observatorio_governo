require "rails_helper"

RSpec.describe "sitemap.xml and robots.txt", type: :request do
  describe "sitemap" do
    let!(:deputy) { create(:deputy, name: "Maria & Silva") }
    let(:doc) { Nokogiri::XML(response.body) }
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
      expect(url.at_xpath("s:lastmod", ns).text).to eq(deputy.updated_at.to_date.iso8601)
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
