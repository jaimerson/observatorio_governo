# A sign-in or sign-up waiting for the 6-digit code we e-mailed. One per address (a new request cancels the old one),
# valid for 10 minutes and 5 tries, used once. Only a keyed digest of the code is stored.
class LoginCode < ApplicationRecord
  LIFETIME = 10.minutes
  MAX_ATTEMPTS = 5

  encrypts :email, deterministic: true
  encrypts :name

  self.filter_attributes += %i[name code_digest]

  normalizes :email, with: ->(email) { email.strip.downcase }
  normalizes :name, with: ->(name) { name.squish.first(100).presence }

  scope :expired, -> { where(expires_at: ..Time.current) }

  # Replaces whatever was pending for the address. The code itself is made when it is sent (SendLoginCodeJob), so it
  # never travels through the job queue.
  def self.start(email, name: nil, follows_consent: false)
    expired.delete_all
    transaction do
      where(email: email).delete_all
      create!(email: email, name: name, follows_consent: follows_consent, expires_at: LIFETIME.from_now)
    end
  end

  # A keyed digest of anything that identifies a person, for rate limit keys and code digests.
  def self.digest(value)
    key = Rails.application.key_generator.generate_key("login_codes", 32)
    OpenSSL::HMAC.hexdigest("SHA256", key, value.to_s)
  end

  # A fresh code, replacing any earlier one: 6 digits, leading zeros kept.
  def new_code!
    code = format("%06d", SecureRandom.random_number(1_000_000))
    update!(code_digest: digest_of(code), attempts: 0, expires_at: LIFETIME.from_now)
    code
  end

  # The pending request for this address if the code is right, using it up; nil otherwise.
  def self.redeem(email, code)
    pending = find_by(email: email.to_s) or return
    # Counted in the database, so parallel guesses can't get more than the limit.
    counted = where(id: pending.id, attempts: ...MAX_ATTEMPTS, expires_at: Time.current..)
              .where.not(code_digest: nil).update_all("attempts = attempts + 1")
    return unless counted == 1 && ActiveSupport::SecurityUtils.secure_compare(pending.code_digest,
                                                                              pending.digest_of(code.to_s))

    pending if where(id: pending.id).delete_all == 1
  end

  def digest_of(code) = self.class.digest("#{id}:#{code}")
end
