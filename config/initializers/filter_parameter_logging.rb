# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += [
  # Password fields
  :passw, :password, :password_confirmation, :password_digest,

  # Email and contact
  :email, :email_address,

  # API and authentication tokens
  :secret, :api_secret,
  :token, :access_token, :request_token, :session_token, :oauth_token,
  :_key, :api_key, :private_key, :public_key,

  # Cryptographic data
  :crypt, :salt, :certificate,
  :checksum, :signature,

  # Personal identification
  :otp, :ssn, :cvv, :cvc,
  :phone_number, :phone, :mobile,

  # Trading and financial data
  :quantity, :price, :amount, :value,
  :position, :holding,

  # Generic patterns (case-insensitive regex)
  /authorization/i,
  /bearer/i,
  /credentials/i
]
