xml.instruct!
# No XHTML elements: with any, a browser shows the file as a run of text instead of an XML tree. So each language is a
# URL of its own, and which is which is said in the pages' <head> (SeoHelper). Portuguese has no parameter.
xml.urlset xmlns: "http://www.sitemaps.org/schemas/sitemap/0.9" do
  @entries.each do |path, lastmod|
    [ "", "?locale=en" ].each do |language|
      xml.url do
        xml.loc "#{request.base_url}#{path}#{language}"
        xml.lastmod lastmod.utc.iso8601 if lastmod
      end
    end
  end
end
