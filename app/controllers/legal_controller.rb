# The terms of use and the privacy and cookie policy pages. Static text (translated) plus who runs the site,
# from LGPD_* settings (config/initializers/lgpd.rb).
class LegalController < ApplicationController
  # Bump when a policy changes in substance.
  UPDATED_ON = Date.new(2026, 12, 26)

  TERMS_UPDATED_ON = Date.new(2026, 12, 30)

  def terms; end

  def privacy; end

  def cookies_policy; end
end
