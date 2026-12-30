module SitemapHelpers
  # Every sitemap file the index lists, as one string.
  def sitemap_files
    get "/sitemap.xml"
    paths = Nokogiri::XML(response.body).remove_namespaces!.xpath("//sitemap/loc").map { |loc| URI(loc.text).path }
    paths.map { |path| get(path) && response.body }.join
  end
end

RSpec.configure { |config| config.include SitemapHelpers, type: :request }
