xml.instruct!
xml.sitemapindex xmlns: "http://www.sitemaps.org/schemas/sitemap/0.9" do
  @files.each do |path|
    xml.sitemap { xml.loc "#{request.base_url}#{path}" }
  end
end
