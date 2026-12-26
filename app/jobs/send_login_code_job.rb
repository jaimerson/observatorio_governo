# Makes the code for a pending sign-in and mails it. The only argument is the row's id: neither the address nor the
# code goes through the queue. A sign-in for an address with no account gets a "no account" mail instead.
class SendLoginCodeJob < ApplicationJob
  queue_as :default

  class DeliveryFailed < StandardError; end

  retry_on DeliveryFailed, wait: 15.seconds, attempts: 3 do |_job, error|
    IssueReporter.error("Could not send a sign-in e-mail: #{error.message}", fingerprint: [ "login-mail" ])
  end

  def perform(login_code_id, locale)
    pending = LoginCode.find_by(id: login_code_id)
    return unless pending && pending.expires_at.future?

    I18n.with_locale(locale) { deliver(pending) }
  end

  private

  def deliver(pending)
    if pending.name || User.exists?(email: pending.email)
      LoginMailer.code(pending.email, pending.new_code!).deliver_now
    else
      LoginMailer.no_account(pending.email).deliver_now
      pending.destroy!
    end
  rescue Net::SMTPError, IOError, SystemCallError, Timeout::Error, OpenSSL::SSL::SSLError => e
    # Only the class: SMTP error messages can quote the address.
    raise DeliveryFailed, e.class.name, cause: nil
  end
end
