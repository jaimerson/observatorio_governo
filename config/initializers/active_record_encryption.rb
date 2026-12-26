# Keys for the encrypted columns (users.token, login_codes.email and name). They come from the environment when set,
# and are otherwise derived from secret_key_base, so no extra secret has to be provisioned. Changing either signs
# everybody out and drops pending sign-ins; nothing else is lost.
Rails.application.config.to_prepare do
  derive = lambda do |purpose|
    Rails.application.key_generator.generate_key("active_record_encryption/#{purpose}", 32).unpack1("H*")
  end

  ActiveRecord::Encryption.config.primary_key =
    ENV["ACTIVE_RECORD_ENCRYPTION_PRIMARY_KEY"].presence || derive.call("primary")
  ActiveRecord::Encryption.config.deterministic_key =
    ENV["ACTIVE_RECORD_ENCRYPTION_DETERMINISTIC_KEY"].presence || derive.call("deterministic")
  ActiveRecord::Encryption.config.key_derivation_salt =
    ENV["ACTIVE_RECORD_ENCRYPTION_KEY_DERIVATION_SALT"].presence || derive.call("salt")
end
