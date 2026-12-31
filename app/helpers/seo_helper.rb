# <head> metadata for search engines and link previews: canonical URL, language
# alternates, Open Graph and Twitter cards. Pages can set content_for :description,
# :og_image (absolute URL) and :og_type.
module SeoHelper
  # Query parameters that change what a page shows (the rest, like ?locale or tracking, don't).
  CANONICAL_PARAMS = %w[uf partido pagina].freeze

  def seo_tags
    return tag.meta(name: "robots", content: "noindex") if content_for?(:noindex)

    description = content_for(:description).presence || t("app.tagline")
    title = [ content_for(:title), t("app.name") ].compact_blank.join(" · ")
    image = content_for(:og_image).presence || "#{request.base_url}/og-image.png"
    alternates = I18n.available_locales.map { |locale|
 tag.link(rel: "alternate", hreflang: locale, href: page_url_for(locale)) }

    safe_join([
                tag.meta(name: "description", content: description),
      tag.link(rel: "canonical", href: page_url_for(I18n.locale)),
      *alternates,
      tag.link(rel: "alternate", hreflang: "x-default", href: page_url_for(I18n.default_locale)),
      tag.meta(property: "og:site_name", content: t("app.name")),
      tag.meta(property: "og:type", content: content_for(:og_type).presence || "website"),
      tag.meta(property: "og:title", content: title),
      tag.meta(property: "og:description", content: description),
      tag.meta(property: "og:url", content: page_url_for(I18n.locale)),
      tag.meta(property: "og:locale", content: I18n.locale.to_s.tr("-", "_")),
      tag.meta(property: "og:image", content: image),
      tag.meta(name: "twitter:card", content: "summary_large_image"),
      tag.meta(name: "twitter:title", content: title),
      tag.meta(name: "twitter:description", content: description),
      tag.meta(name: "twitter:image", content: image)
              ], "\n    ")
  end

  # Absolute URL of the current page in a language, without tracking or other stray parameters.
  def page_url_for(locale)
    params = request.query_parameters.slice(*CANONICAL_PARAMS).compact_blank
    params["locale"] = locale.to_s unless locale.to_sym == I18n.default_locale
    query = params.to_query
    "#{request.base_url}#{request.path}#{"?#{query}" if query.present?}"
  end
end
