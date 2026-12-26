# The visitor's cookie choice and the optional cookies it governs.
#
# Nothing is stored in the browser before the visitor chooses, and nothing optional
# after "declined". The cookie policy page must list every cookie we set:
#   cookie_consent  "declined" | "accepted" (language) | "all" (language and analytics),
#                   strictly necessary: remembers the choice
#   locale          the language preference, set only after accepting
#   _ga, _ga_<id>   Google Analytics, set by its script, loaded only after "all"
# Ours last a year, so consent is asked for again at least once a year.
#
# A choice covers only what the banner said when it was made: someone who accepted the language cookie before
# analytics existed is asked again (`ask?`), and is not tracked meanwhile.
class CookieConsent
  CONSENT_COOKIE = :cookie_consent
  LOCALE_COOKIE = :locale
  CHOICES = %w[accepted all declined].freeze
  LIFETIME = 1.year

  def initialize(cookies, analytics_available: Rails.configuration.x.analytics.measurement_id.present?)
    @cookies = cookies
    @analytics_available = analytics_available
  end

  def analytics_available? = @analytics_available
  def status = (CHOICES.find { |choice| choice == @cookies[CONSENT_COOKIE].to_s })
  def accepted? = %w[accepted all].include?(status)
  def declined? = status == "declined"
  def undecided? = status.nil?
  def analytics? = analytics_available? && status == "all"
  def ask? = undecided? || (analytics_available? && status == "accepted")

  # The value the "accept" buttons send: what their text describes.
  def acceptance = analytics_available? ? "all" : "accepted"

  def accept!(choice = "accepted")
    write(CONSENT_COOKIE, choice == "all" && analytics_available? ? "all" : "accepted")
  end

  # Declining (or withdrawing) also removes what accepting had allowed. The Analytics cookies are removed by the
  # page itself (analytics_controller.js), which is where they are set.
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
