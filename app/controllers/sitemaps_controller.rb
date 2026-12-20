# /sitemap.xml, generated from the database on request and cached for a while.
# One <url> per page and per deputy, each with its language alternates.
class SitemapsController < ApplicationController
  CACHE_FOR = 12.hours

  def show
    @pages = [ root_path, deputies_path, privacy_path, cookies_policy_path ]
    @deputies = Deputy.order(:id).select(:id, :name, :updated_at)
    expires_in CACHE_FOR, public: true
    return unless stale?(last_modified: Deputy.maximum(:updated_at) || Time.zone.at(0), public: true)

    render formats: :xml
  end

  private

  helper_method :alternates

  # [[hreflang, url], ...]: Portuguese is the canonical (no parameter), English adds ?locale=en.
  def alternates(path)
    [ [ "pt-BR", "#{request.base_url}#{path}" ], [ "en", "#{request.base_url}#{path}?locale=en" ], [ "x-default", "#{request.base_url}#{path}" ] ]
  end
end
