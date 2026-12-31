# /sitemap.xml lists the sitemap files, each generated from the database on request and cached for a while:
# /sitemaps/paginas.xml, /sitemaps/partidos.xml and /sitemaps/deputados-N.xml. Every page is listed once per language.
class SitemapsController < ApplicationController
  CACHE_FOR = 12.hours

  # XML documents, not pages: the Content-Security-Policy would also apply to the browser's own
  # XML viewer, which needs inline styles to draw the tree (and shows it unstyled when blocked).
  content_security_policy false

  before_action { expires_in CACHE_FOR, public: true }


  def index
    @files = [ pages_sitemap_path, parties_sitemap_path,
               *(1..SitemapEntries.files).map { |number| deputies_sitemap_path(number) } ]
  end

  def pages
    urlset [ root_path, deputies_path, news_path, propositions_path, terms_path, privacy_path, cookies_policy_path,
             states_path, *State.order(:abbreviation).map { |state| state_path(state, locale: nil) } ]
  end

  def parties = urlset([ parties_path, *party_pages ])

  def deputies
    entries = SitemapEntries.call(params[:number].to_i)
    return head :not_found if entries.empty?
    return unless stale?(last_modified: entries.filter_map(&:lastmod).max || Time.zone.at(0), public: true)

    urlset entries.map { |entry| [ entry_path(entry), entry.lastmod ] }
  end

  private

  # entries: paths, or [path, lastmod] pairs.
  def urlset(entries)
    @entries = entries
    render :urlset
  end

  # Each party's page, and for those with seats (the ones with something to show) its bills and spending.
  def party_pages
    Party.listed.order(:identifier).flat_map do |party|
      next party_path(party, locale: nil) unless party.seated?

      %i[party_path propositions_party_path expenses_party_path].map { |name| public_send(name, party, locale: nil) }
    end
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
