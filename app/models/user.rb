class User < ApplicationRecord
  has_secure_password
  generates_token_for :email_verification, expires_in: 24.hours do
    email_verified
  end

  normalizes :email_address, with: ->(e) { e.strip.downcase }

  validates :email_address,
            presence: true,
            uniqueness: { case_sensitive: false },
            format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :full_name, presence: true
  validates :password,
    presence: true,
    length: { minimum: 8, message: "must be at least 8 characters" },
    format: {
      with: /\A(?=.*[a-z])(?=.*[A-Z])(?=.*\d)(?=.*[@$!%*?&#])[A-Za-z\d@$!%*?&#]+\z/,
      message: "must include at least one uppercase letter, one lowercase letter, one number, and one special character (@$!%*?&#)"
    },
    if: :password_digest_changed?
  validates :telegram_chat_id,
    presence: { message: "is required when Telegram notifications are enabled" },
    if: :telegram_notification_enabled?
  validate :at_least_one_active_admin, if: :deactivating_admin?

  has_many :sessions, dependent: :destroy
  has_many :api_configurations, dependent: :destroy
  has_many :screeners, dependent: :destroy
  has_many :strategies, dependent: :destroy
  has_many :notifications, as: :recipient, dependent: :delete_all
  has_many :orders, dependent: :destroy
  has_many :backtests, dependent: :destroy

  def generate_telegram_connect_token!
    update!(telegram_connect_token: SecureRandom.urlsafe_base64(32))
    telegram_connect_token
  end

  def telegram_connect_url
    return nil if telegram_connect_token.blank?
    bot_username = Rails.application.credentials.dig(:telegram, :bot_username)
    "https://t.me/#{bot_username}?start=#{telegram_connect_token}"
  end

  def disconnect_telegram!
    update!(
      telegram_chat_id: nil,
      telegram_notification_enabled: false,
      telegram_connect_token: nil
    )
  end

  private

  def deactivating_admin?
    admin? && active_changed? && !active?
  end

  def at_least_one_active_admin
    return if User.where(admin: true, active: true).where.not(id: id).exists?

    errors.add(:base, "At least one active admin user must exist")
  end
end
