# Somebody with an account: name, e-mail, Google's subject id if they use Google, and whether they agreed to
# us storing who they follow. Nothing else.
class User < ApplicationRecord
  has_many :follows, dependent: :delete_all

  # The text of the consent shown at sign-up. Bump it when the wording changes in substance.
  FOLLOWS_CONSENT_VERSION = "2026-12-26".freeze

  # Its sessions go with it: the foreign key deletes them.
  has_many :user_sessions

  # Masked in logs and #inspect (email already is, by filter_parameters).
  self.filter_attributes += %i[name google_uid]

  normalizes :email, with: ->(email) { email.strip.downcase }
  normalizes :name, with: ->(name) { name.squish.first(100) }

  # The made-up users of development databases (script/sample_users.sql).
  scope :samples, -> { where("email LIKE ?", "%@example.com").order(:email) }

  validates :name, presence: true
  validates :email, presence: true, uniqueness: true, format: URI::MailTo::EMAIL_REGEXP

  def follows_consent? = follows_consented_at.present?

  # Records when, and to which text. Keeps the first record if already given.
  def give_follows_consent!
    return if follows_consent?

    update!(follows_consented_at: Time.current, follows_consent_version: FOLLOWS_CONSENT_VERSION)
  end

  # Withdrawing it deletes what was followed.
  def withdraw_follows_consent!
    transaction do
      follows.delete_all
      update!(follows_consented_at: nil, follows_consent_version: nil)
    end
  end
end
