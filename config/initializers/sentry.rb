# Error monitoring (Sentry), server side only: no browser SDK, so no extra cookies or
# scripts for visitors. Off unless SENTRY_DSN is set (it is not in test).
# No personal data is sent: send_default_pii stays off and ErrorReporting.scrub removes
# query strings (search terms). Logs and profiling are deliberately not enabled.
# Disclosed on the privacy policy page (legal.privacy.third_parties.monitoring).
Sentry.init do |config|
  config.dsn = ENV["SENTRY_DSN"].presence
  config.release = ENV["SENTRY_RELEASE"].presence
  config.send_default_pii = false

  # Every trace locally; a tenth in production (override with SENTRY_TRACES_SAMPLE_RATE).
  config.traces_sample_rate = Float(ENV.fetch("SENTRY_TRACES_SAMPLE_RATE", Rails.env.production? ? "0.1" : "1.0"))

  # Throttling is normal operation (jobs reschedule themselves), not an error.
  config.excluded_exceptions += [ "Camara::Throttled" ]

  config.before_send = ->(event, _hint) { ErrorReporting.scrub(event) }
  config.before_send_transaction = ->(event, _hint) { ErrorReporting.scrub(event) }
end
