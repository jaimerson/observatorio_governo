# The visitor's cookie choice and the one optional cookie it governs (language).
#
# Nothing is stored in the browser before the visitor chooses, and nothing optional
# after "declined". Two cookies exist (see the cookie policy page, which must list
# every cookie we set):
#   cookie_consent  "accepted" | "declined", strictly necessary: remembers the choice
#   locale          the language preference, set only after "accepted"
# Both last a year, so consent is asked for again at least once a year.
class CookieConsent
  CONSENT_COOKIE = :cookie_consent
  LOCALE_COOKIE = :locale
  CHOICES = %w[accepted declined].freeze
  LIFETIME = 1.year

  def initialize(cookies)
    @cookies = cookies
  end

  def status = (CHOICES.find { |choice| choice == @cookies[CONSENT_COOKIE].to_s })
  def accepted? = status == "accepted"
  def declined? = status == "declined"
  def undecided? = status.nil?

  def accept! = write(CONSENT_COOKIE, "accepted")

  # Declining (or withdrawing) also removes what accepting had allowed.
  def decline!
    write(CONSENT_COOKIE, "declined")
    forget_locale
  end

  # The saved language, if consent was given and it is one we ship.
  def stored_locale
    value = @cookies[LOCALE_COOKIE].to_s
    value if accepted? && I18n.available_locales.map(&:to_s).include?(value)
  end

  # Saves the language preference, only when allowed.
  def remember_locale(locale)
    write(LOCALE_COOKIE, locale.to_s) if accepted?
  end

  def forget_locale
    @cookies.delete(LOCALE_COOKIE)
  end

  private

  def write(name, value)
    @cookies[name] =
{ value: value, expires: LIFETIME.from_now, httponly: true, same_site: :lax, secure: Rails.env.production? }
  end
end
