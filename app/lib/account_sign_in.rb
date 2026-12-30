# Finds or creates the account of somebody Google has vouched for. Accounts are recognised by Google's subject id only:
# an address can change hands, so matching one never gives access to somebody else's account.
module AccountSignIn
  module_function

  # nil unless Google says the address is verified, or when the address belongs to another account. The follows
  # consent box only counts when the account is created: signing in never changes what somebody already decided.
  def from_google(auth, follows_consent:)
    info = auth.info
    return unless [ true, "true" ].include?(info.email_verified) && info.email.present? && auth.uid.present?

    email = info.email.strip.downcase
    once_more_on_duplicate do
      returning(auth.uid, email, info.name) || create(auth.uid, email, info.name, follows_consent)
    end
  end

  # The account of this Google user, with its name and address brought up to date.
  def returning(uid, email, name)
    user = User.find_by(google_uid: uid) or return

    user.name = name if name.present?
    user.email = email unless User.where.not(id: user.id).exists?(email: email)
    user.save! if user.changed?
    user
  end

  def create(uid, email, name, follows_consent)
    User.transaction(requires_new: true) do
      user = User.create!(google_uid: uid, email: email, name: name.presence || email.split("@").first)
      user.give_follows_consent! if follows_consent
      user
    end
  end

  # Two requests creating the same account at once: the second finds the first's. The database's message quotes the
  # address, so only the error's class is reported.
  def once_more_on_duplicate
    attempts = 0
    begin
      yield
    rescue ActiveRecord::RecordNotUnique, ActiveRecord::RecordInvalid => e
      retry if (attempts += 1) < 2

      IssueReporter.warn("Could not create an account (#{e.class.name})", fingerprint: "account-create")
      nil
    end
  end
end
