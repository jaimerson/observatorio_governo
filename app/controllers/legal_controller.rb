# The privacy and cookie policy pages. Static text (translated) plus who runs the site,
# from LGPD_* settings (config/initializers/lgpd.rb).
class LegalController < ApplicationController
  # Bump when a policy changes in substance.
  UPDATED_ON = Date.new(2026, 12, 20)

  def privacy; end

  def cookies_policy; end
end
