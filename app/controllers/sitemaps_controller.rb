# /sitemap.xml, generated from the database on request and cached for a while.
# One <url> per page and per deputy page (profile, bills, spending), each with its language alternates.
class SitemapsController < ApplicationController
  CACHE_FOR = 12.hours

  # An XML document, not a page: the Content-Security-Policy would also apply to the browser's own
  # XML viewer, which needs inline styles to draw the tree (and shows it unstyled when blocked).
  content_security_policy false

  def show
    @pages = [ root_path, deputies_path, news_path, propositions_path, terms_path, privacy_path, cookies_policy_path ]
    @entries = SitemapEntries.call
    @pages += [ parties_path, *party_pages ]
    expires_in CACHE_FOR, public: true
    return unless stale?(last_modified: @entries.filter_map(&:lastmod).max || Time.zone.at(0), public: true)

    render formats: :xml
  end

  private

  helper_method :alternates, :entry_path

  # Each party's page, and for those with seats (the ones with bills to show) the list of its bills.
  def party_pages
    Party.listed.order(:identifier).flat_map do |party|
      [ party_path(party, locale: nil), (propositions_party_path(party, locale: nil) if party.seated?) ].compact
    end
  end

  # [[hreflang, url], ...]: Portuguese is the canonical (no parameter), English adds ?locale=en.
  def alternates(path)
    [ [ "pt-BR", "#{request.base_url}#{path}" ], [ "en", "#{request.base_url}#{path}?locale=en" ],
[ "x-default", "#{request.base_url}#{path}" ] ]
  end

  def entry_path(entry)
    case entry.kind
    when "projects" then deputy_projects_path(entry.deputy, locale: nil)
    when "expenses" then deputy_expenses_path(entry.deputy, locale: nil)
    when "assets" then deputy_assets_path(entry.deputy, locale: nil)
    else deputy_path(entry.deputy, locale: nil)
    end
  end
end
