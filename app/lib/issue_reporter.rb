# One place to say "this is worth knowing about": logs the message and reports it to Sentry with the same
# severity. Use it instead of a bare `Rails.logger.warn/error` for anything somebody should look at; keep
# `Rails.logger` for debug/info noise. Messages and `extra` must not hold personal data. `fingerprint` groups
# messages that differ only in numbers or ids into one Sentry issue.
module IssueReporter
  module_function

  def warn(message, fingerprint: nil, **extra)
    report(:warn, message, fingerprint, extra)
  end

  def error(message, fingerprint: nil, **extra)
    report(:error, message, fingerprint, extra)
  end

  def report(level, message, fingerprint, extra)
    Rails.logger.public_send(level, message)
    options = { level: level == :warn ? :warning : :error, extra: extra }
    options[:fingerprint] = Array(fingerprint) if fingerprint
    Sentry.capture_message(message, **options)
  rescue StandardError => e
    Rails.logger.error("IssueReporter: could not report to Sentry (#{e.class})")
  end
  private_class_method :report
end
