# Reads an RSS 2.0 or Atom document into the few things we keep. The XML comes from third parties: a document with
# a DTD is refused (no entity expansion, no external references) and nothing is ever fetched while parsing.
module NewsFeedParser
  # summary is what may be shown. body is the article's text, when the item carries it apart from the description, and
  # description is that element untouched: in some feeds it is the article itself. Neither is ever shown.
  # image_url and image_credit are the article's picture, when the feed has one; the source decides if we may use it.
  Item = Data.define(:url, :title, :summary, :description, :body, :published_at, :categories, :image_url,
                     :image_credit)

  ATOM = "http://www.w3.org/2005/Atom".freeze
  TITLE_LENGTH = 300
  SUMMARY_LENGTH = 300 # what we show
  FULL_TEXT_LENGTH = 1_000 # a "summary" longer than this is the article itself, which is never excerpted
  TEXT_LENGTH = 50_000 # of an article's text, kept and never shown
  CONTENT = "http://purl.org/rss/1.0/modules/content/".freeze
  URL_LENGTH = 1_000
  CREDIT_LENGTH = 150
  MEDIA = "http://search.yahoo.com/mrss/".freeze
  # Folha links through a redirector that holds the article's address after a "*".
  REDIRECTOR = %r{\Ahttps://redir\.folha\.com\.br/[^*]*\*}
  TRAILER = /\s*(?:Leia mais \([^()]*\)|O post .{1,300} apareceu primeiro em [^.]{1,60}\.)\z/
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

    Item.new(url: url, title: title, summary: summary(node), description: description(node), body: body(node),
             published_at: time(child(node, "pubDate") || child(node, "published") || child(node, "updated")),
             categories: categories(node), **image(node))
  end

  # { image_url:, image_credit: }. The first there is of: the item's own picture element (Agência Brasil's
  # imagem-destaque, Media RSS, an enclosure) or the first picture of the article's markup. The description is not
  # searched: it holds logos and tracking pixels.
  def image(node)
    url, credit = element_image(node) || markup_image(node)
    url = HttpUrl.sanitize(url.to_s.strip)
    url = nil if url && url.length > URL_LENGTH
    { image_url: url, image_credit: (text(credit).truncate(CREDIT_LENGTH).presence if url) }
  end

  def element_image(node)
    featured = child(node, "imagem-destaque")
    return [ featured, nil ] if featured

    media = node.xpath(".//m:content[not(@medium='video')] | .//m:thumbnail", m: MEDIA).find { |e| e["url"] }
    media ||= node.element_children.find { |e| e.name == "enclosure" && e["type"].to_s.start_with?("image/") }
    [ media["url"], media.at_xpath("./m:credit", m: MEDIA)&.text ] if media
  end

  # The Câmara puts the photographer beside the picture, in a "midia-creditos" block of the same container.
  def markup_image(node)
    img = Nokogiri::HTML5.fragment(encoded(node).to_s).at_css("img[src]")
    [ img["src"], img.ancestors(".image-container").first&.at_css(".midia-creditos")&.inner_html ] if img
  end

  # The feed's own summary, cut between words with an ellipsis. nil when the item only carries the article's text.
  def summary(node)
    value = [ child(node, "subtitle"), child(node, "description") || child(node, "summary") ]
            .map { |part| plain_summary(part) }.reject { |part| part.length > FULL_TEXT_LENGTH }
            .compact_blank.uniq.join(" ")
    value.truncate(SUMMARY_LENGTH, separator: " ", omission: "…").presence
  end

  def description(node) = long_text(child(node, "description") || child(node, "summary"))

  # content:encoded or atom:content, by namespace: media:content is a picture, with its credit as text.
  def body(node) = long_text(encoded(node))

  def encoded(node)
    element = node.element_children.find do |child|
      namespace = child.namespace&.href
      (child.name == "encoded" && namespace == CONTENT) || (child.name == "content" && namespace == ATOM)
    end
    element&.text
  end

  def long_text(value) = plain_summary(value).truncate(TEXT_LENGTH, separator: " ").presence

  # Folha ends every summary with "Leia mais (date)", The Intercept (WordPress) with "O post … apareceu primeiro em …".
  def plain_summary(value) = text(value).sub(TRAILER, "")

  def categories(node)
    node.element_children.select { |element| element.name == "category" }
        .filter_map { |element| (element["term"] || element.text).strip.presence }
  end

  # The text of the item's own child of that name, whatever its namespace (atom:subtitle in an RSS feed).
  def child(node, name)
    node.element_children.find { |element| element.name == name && element.text.present? }&.text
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
    url = HttpUrl.sanitize(value.to_s.strip.sub(REDIRECTOR, ""))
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
