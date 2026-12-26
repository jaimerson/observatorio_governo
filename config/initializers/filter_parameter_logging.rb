# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc,
  :supplier_tax_id,
  :cpf, # also masks it in model #inspect (ActiveRecord reuses this list)
  /\Afull_name\z/, /\Acode\z/ # sign-up name, and sign-in codes (also Google's)
]
