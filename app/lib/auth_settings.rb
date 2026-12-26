# Which ways of signing in this deployment offers. One that isn't configured has no button.
module AuthSettings
  module_function

  # Never in development, which has the sample-user selector instead.
  def google? = !Rails.env.development? && ENV["GOOGLE_CLIENT_ID"].present? && ENV["GOOGLE_CLIENT_SECRET"].present?

  # Development only: sign in as one of the sample users.
  def dev_selector? = Rails.env.development?

  def any? = google? || dev_selector?
end
