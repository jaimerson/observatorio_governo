xml.instruct!
xml.urlset xmlns: "http://www.sitemaps.org/schemas/sitemap/0.9", "xmlns:xhtml" => "http://www.w3.org/1999/xhtml" do
  url = lambda do |path, lastmod = nil|
    xml.url do
      xml.loc "#{request.base_url}#{path}"
      xml.lastmod lastmod.utc.iso8601 if lastmod
      alternates(path).each { |lang, href| xml.tag!("xhtml:link", rel: "alternate", hreflang: lang, href: href) }
    end
  end

  @pages.each { |path| url.call(path) }
  @entries.each { |entry| url.call(entry_path(entry), entry.lastmod) }
end
