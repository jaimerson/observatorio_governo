# One signed-in device. The login cookie holds this row's id and a random token; only the token's digest is kept, so
# the database alone cannot sign anyone in. Removing the row signs that device out.
class UserSession < ApplicationRecord
  LIFETIME = 30.days

  belongs_to :user

  scope :live, -> { where(expires_at: Time.current..) }
  scope :expired, -> { where(expires_at: ...Time.current) }

  # Returns the session and its token, which exists nowhere else.
  def self.start!(user, user_agent:)
    token = SecureRandom.hex(32)
    session = create!(user: user, token_digest: digest(token), device_name: DeviceName.from(user_agent),
                      expires_at: LIFETIME.from_now)
    [ session, token ]
  end

  def self.digest(token) = Digest::SHA256.hexdigest(token)

  def matches?(token) = ActiveSupport::SecurityUtils.secure_compare(token_digest, self.class.digest(token.to_s))
end
