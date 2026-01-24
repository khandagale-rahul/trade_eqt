class User < ApplicationRecord
  has_secure_password

  normalizes :email_address, with: ->(e) { e.strip.downcase }

  validates :email_address,
            presence: true,
            uniqueness: { case_sensitive: false },
            format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :full_name, presence: true
  validates :password,
    presence: true,
    length: { minimum: 6, message: "must be at least 6 characters" },
    format: {
      with: /\A(?=.*[a-z])(?=.*[A-Z])(?=.*\d)(?=.*[@$!%*?&#])[A-Za-z\d@$!%*?&#]{8,}\z/,
      message: "must include at least one uppercase letter, one lowercase letter, one number, and one special character (@$!%*?&#)"
    },
    if: :password_digest_changed?

  has_many :sessions, dependent: :destroy
  has_many :api_configurations, dependent: :destroy
  has_many :screeners, dependent: :destroy
  has_many :strategies, dependent: :destroy
  has_many :notifications, as: :recipient, dependent: :delete_all
end
