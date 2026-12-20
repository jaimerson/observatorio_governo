xml.instruct!
xml.urlset xmlns: "http://www.sitemaps.org/schemas/sitemap/0.9", "xmlns:xhtml" => "http://www.w3.org/1999/xhtml" do
  @pages.each do |path|
    xml.url do
      xml.loc "#{request.base_url}#{path}"
      alternates(path).each { |lang, href| xml.tag!("xhtml:link", rel: "alternate", hreflang: lang, href: href) }
    end
  end

  @deputies.each do |deputy|
    path = deputy_path(deputy, locale: nil)
    xml.url do
      xml.loc "#{request.base_url}#{path}"
      xml.lastmod deputy.updated_at.to_date.iso8601
      alternates(path).each { |lang, href| xml.tag!("xhtml:link", rel: "alternate", hreflang: lang, href: href) }
    end
  end
end
