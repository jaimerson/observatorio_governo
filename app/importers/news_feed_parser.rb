# Reads an RSS 2.0 or Atom document into the few things we keep. The XML comes from third parties: a document with
# a DTD is refused (no entity expansion, no external references) and nothing is ever fetched while parsing.
module NewsFeedParser
  Item = Data.define(:url, :title, :description, :published_at)

  ATOM = "http://www.w3.org/2005/Atom".freeze
  TITLE_LENGTH = 300
  DESCRIPTION_LENGTH = 1_000 # some outlets put the whole article in the description; we don't keep that
  URL_LENGTH = 1_000
  TRACKING_PARAMS = /\A(utm_|at_)|\A(fbclid|gclid|dclid|msclkid|igshid|mc_cid|mc_eid|srsltid|origem|ref)\z/

  module_function

  # The items with a usable link and title, newest first as the outlet lists them.
  def parse(body)
    document = xml(body)
    nodes = document.xpath("/rss/channel/item")
    nodes = document.xpath("/a:feed/a:entry", a: ATOM) if nodes.empty?
    root = document.root
    raise News::Error, "not an RSS or Atom feed" unless root && %w[rss feed].include?(root.name)

    nodes.filter_map { |node| item(node) }
  end

  def xml(body)
    # Look before parsing, so a hostile DTD never reaches libxml2: whatever comes before the root element.
    prolog = body.b.split(/<(?:rss|feed)\b/n, 2).first.to_s
    raise News::Error, "XML with a DTD is refused" if prolog.match?(/<!(?:DOCTYPE|ENTITY)/in)

    document = Nokogiri::XML(body) { |config| config.strict.nonet }
    raise News::Error, "XML with a DTD is refused" if document.internal_subset

    document
  rescue Nokogiri::XML::SyntaxError => e
    raise News::Error, "invalid XML (#{e.class.name.demodulize})"
  end

  def item(node)
    url = canonical_url(link(node))
    title = text(child(node, "title")).truncate(TITLE_LENGTH)
    return if url.nil? || title.blank?

    description = [ child(node, "subtitle"), child(node, "description") || child(node, "summary") ]
                  .map { |value| text(value) }.compact_blank.uniq.join(" ").truncate(DESCRIPTION_LENGTH)
    Item.new(url: url, title: title, description: description.presence,
             published_at: time(child(node, "pubDate") || child(node, "published") || child(node, "updated")))
  end

  # The text of the item's own child of that name, whatever its namespace (atom:subtitle in an RSS feed).
  def child(node, name)
    node.element_children.find { |element| element.name == name }&.text
  end

  def link(node)
    links = node.element_children.select { |element| element.name == "link" }
    link = links.find { |element| element["href"] && element["rel"].in?([ nil, "alternate" ]) } ||
           links.find { |element| element.text.present? }
    link && (link["href"] || link.text)
  end

  # Plain text of a value that may hold HTML.
  def text(value)
    return "" if value.blank?

    fragment = Nokogiri::HTML5.fragment(value)
    fragment.css("script, style").remove
    fragment.css("br, p, div, li").each { |element| element.add_next_sibling(" ") }
    fragment.text.squish
  end

  def canonical_url(value)
    url = HttpUrl.sanitize(value)
    return if url.nil? || url.length > URL_LENGTH

    uri = URI.parse(url)
    uri.fragment = nil
    uri.userinfo = nil
    uri.host = uri.host.downcase
    if uri.query
      kept = uri.query.split("&").reject { |pair| pair.split("=", 2).first.to_s.match?(TRACKING_PARAMS) }
      uri.query = kept.join("&").presence
    end
    uri.to_s
  rescue URI::Error
    nil
  end

  def time(value)
    Time.zone.parse(value.to_s.strip) if value.present?
  rescue ArgumentError, RangeError
    nil
  end
end
