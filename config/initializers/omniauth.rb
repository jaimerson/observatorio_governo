# Google sign-in, redirect flow only (no Google script on our pages). Mounted only where it is configured (never in
# development); tests use OmniAuth's test mode and never reach Google.
configured = ENV["GOOGLE_CLIENT_ID"].present? && ENV["GOOGLE_CLIENT_SECRET"].present?
if Rails.env.test? || (configured && !Rails.env.development?)
  Rails.application.config.middleware.use OmniAuth::Builder do
    provider :google_oauth2, ENV.fetch("GOOGLE_CLIENT_ID", "test"), ENV.fetch("GOOGLE_CLIENT_SECRET", "test"),
             scope: "openid email profile", access_type: "online", prompt: "select_account"
  end
end

OmniAuth.config.logger = Rails.logger
# The consent box travels with the form that leaves for Google; remember it for the way back.
OmniAuth.config.before_request_phase do |env|
  env["rack.session"]["follows_consent"] = Rack::Request.new(env).POST["follows_consent"] == "1"
end
# Always our own page, also in development.
OmniAuth.config.on_failure = proc { |env| [ 302, { "location" => "/auth/failure" }, [] ] }
