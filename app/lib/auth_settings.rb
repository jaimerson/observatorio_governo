# Which ways of signing in this deployment offers. A method that isn't configured has no button and no working route.
module AuthSettings
  module_function

  def google? = ENV["GOOGLE_CLIENT_ID"].present? && ENV["GOOGLE_CLIENT_SECRET"].present?

  # Development writes mails to files and tests keep them in memory; production needs a mail server.
  def email? = !Rails.env.production? || ENV["SMTP_ADDRESS"].present?

  # Development only: sign in as one of the sample users.
  def dev_selector? = Rails.env.development?

  def any? = google? || email? || dev_selector?

  # The public host the site's own mails come from and link to: the first of APP_HOST.
  def mail_host = ENV["APP_HOST"].to_s.split(",").first&.strip.presence || "localhost"

  def mail_from = "noreply@#{mail_host}"
end
