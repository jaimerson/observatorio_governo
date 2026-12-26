# Finds or creates the account behind a proven e-mail address, from a redeemed code or from Google. The same verified
# address is one account however it was proven.
module AccountSignIn
  module_function

  # nil when there is no account and no name to make one with (a sign-in for an unknown address).
  def from_code(pending)
    once_more_on_duplicate { from_proven_address(pending) }
  end

  def from_proven_address(pending)
    user = User.find_by(email: pending.email)
    user ||= User.create!(name: pending.name, email: pending.email) if pending.name
    user&.give_follows_consent! if pending.follows_consent
    user
  end

  # nil unless Google says the address is verified.
  def from_google(auth, follows_consent:)
    info = auth.info
    return unless [ true, "true" ].include?(info.email_verified) && info.email.present? && auth.uid.present?

    once_more_on_duplicate { from_google_profile(auth.uid, info.email.strip.downcase, info.name, follows_consent) }
  end

  def from_google_profile(uid, email, name, follows_consent)
    user = User.find_by(google_uid: uid) || User.find_by(email: email) ||
           User.new(name: name.presence || email.split("@").first, email: email)
    user.google_uid = uid
    user.save!
    user.give_follows_consent! if follows_consent
    user
  end

  # Two requests creating the same account at once: the second finds the first's. The database's message quotes the
  # address, so it must not reach the logs or Sentry.
  def once_more_on_duplicate
    attempts = 0
    begin
      User.transaction(requires_new: true) { yield }
    rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid => e
      retry if (attempts += 1) < 2
      raise ActiveRecord::RecordNotSaved.new("could not save the account (#{e.class.name})"), cause: nil
    end
  end
end
