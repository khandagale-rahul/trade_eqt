class User < ApplicationRecord
  has_secure_password

  normalizes :email_address, with: ->(e) { e.strip.downcase }

  validates :email_address, presence: true, uniqueness: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :password,
    presence: true,
    length: { minimum: 12, message: "must be at least 12 characters" },
    format: {
      with: /\A(?=.*[a-z])(?=.*[A-Z])(?=.*\d)(?=.*[@$!%*?&#])[A-Za-z\d@$!%*?&#]/,
      message: "must include at least one uppercase letter, one lowercase letter, one number, and one special character (@$!%*?&#)"
    },
    if: :password_digest_changed?
  validate :password_not_common, if: -> { password_digest_changed? && password.present? }
  validates :full_name, presence: true

  has_many :sessions, dependent: :destroy
  has_many :api_configurations, dependent: :destroy
  has_many :screeners, dependent: :destroy
  has_many :strategies, dependent: :destroy
  has_many :notifications, as: :recipient, dependent: :delete_all

  private

  def password_not_common
    common_passwords = %w[
      password password123 password1234 admin admin123 trading trading123
      zerodha zerodha123 qwerty qwerty123 123456 12345678 1234567890
      welcome welcome123 letmein letmein123
    ]
    if common_passwords.include?(password&.downcase)
      errors.add(:password, "is too common. Please choose a stronger password.")
    end
  end
end
