# /robots.txt, dynamic so the Sitemap line carries this site's own host.
class RobotsController < ApplicationController
  def show
    expires_in 1.day, public: true
    render plain: <<~ROBOTS
      User-agent: *
      Allow: /
      # Search results and the autocomplete fragments are not pages worth indexing.
      Disallow: /*?*q=
      Disallow: /deputados/sugestoes
      Disallow: /consentimento

      Sitemap: #{sitemap_url(locale: nil)}
    ROBOTS
  end
end
