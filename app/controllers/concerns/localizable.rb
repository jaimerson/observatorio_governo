# Language and cookie-consent handling shared by the application and the error pages.
#
# The language is, in order: ?locale= (an explicit choice), the saved preference
# (a cookie, only if the visitor accepted cookies), then pt-BR. A language that was
# chosen explicitly is saved when cookies are accepted; without consent it lives in
# the URL only (links and forms carry ?locale=).
module Localizable
  extend ActiveSupport::Concern

  included do
    around_action :switch_locale
    helper_method :cookie_consent, :locale_in_urls?
  end

  def cookie_consent = @cookie_consent ||= CookieConsent.new(cookies)

  # Keep a non-default language in generated links, unless the cookie already holds it.
  def default_url_options
    locale_in_urls? ? { locale: I18n.locale } : {}
  end

  def locale_in_urls?
    I18n.locale != I18n.default_locale && cookie_consent.stored_locale != I18n.locale.to_s
  end

  private

  def switch_locale(&)
    requested = supported_locale(params[:locale])
    cookie_consent.forget_locale unless cookie_consent.accepted? # e.g. consent was withdrawn
    cookie_consent.remember_locale(requested) if requested
    I18n.with_locale(requested || cookie_consent.stored_locale || I18n.default_locale, &)
  end

  # The locale if we ship it, else nil.
  def supported_locale(value)
    value = value.to_s
    value if I18n.available_locales.map(&:to_s).include?(value)
  end
end
