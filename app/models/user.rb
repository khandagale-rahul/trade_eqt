class User < ApplicationRecord
  include PublicIdentifiable
  include Plannable
  include DisposableEmailBlockable

  has_secure_password validations: false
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
    length: { minimum: 8, maximum: ActiveModel::SecurePassword::MAX_PASSWORD_LENGTH_ALLOWED, too_short: "must be at least 8 characters" },
    format: {
      with: /\A(?=.*[a-z])(?=.*[A-Z])(?=.*\d)(?=.*[@$!%*?&#])[A-Za-z\d@$!%*?&#]+\z/,
      message: "must include at least one uppercase letter, one lowercase letter, one number, and one special character (@$!%*?&#)"
    },
    if: -> { provider.blank? && (new_record? || password_digest_changed?) }
  validates_confirmation_of :password, allow_blank: true, if: -> { provider.blank? }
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
  has_many :subscriptions, dependent: :destroy
  has_many :backtests, dependent: :destroy
  has_one :current_subscription, -> { current.order(created_at: :desc) }, class_name: "Subscription"

  def current_plan
    @current_plan ||= current_subscription&.plan || Plan.free
  end

  def oauth_user?
    provider.present?
  end

  EmailPasswordAccountExists = Class.new(StandardError)

  def self.find_or_create_from_oauth(auth)
    user = find_by(provider: auth.provider, uid: auth.uid)
    return user if user

    user = find_by(email_address: auth.info.email)
    if user
      raise EmailPasswordAccountExists unless user.oauth_user?
      return user
    end

    create!(
      provider: auth.provider,
      uid: auth.uid,
      email_address: auth.info.email,
      full_name: auth.info.name,
      email_verified: true
    )
  rescue ActiveRecord::RecordNotUnique
    # Two concurrent requests raced to create the same OAuth user; find and return the winner.
    find_by!(provider: auth.provider, uid: auth.uid)
  end

  def generate_telegram_connect_token!
    update!(telegram_connect_token: SecureRandom.urlsafe_base64(32))
    telegram_connect_token
  end

  def telegram_connect_url
    return nil if telegram_connect_token.blank?
    bot_username = Rails.application.credentials.dig(:telegram, :bot_username)
    "https://t.me/#{bot_username}?start=#{telegram_connect_token}"
  end

  def disconnect_google!
    raise "Cannot disconnect Google without a password set" if password_digest.blank?
    update!(provider: nil, uid: nil)
  end

  def disconnect_telegram!
    update!(
      telegram_chat_id: nil,
      telegram_notification_enabled: false,
      telegram_connect_token: nil
    )
  end

  after_create :assign_free_plan

  private

  def assign_free_plan
    free_plan = Plan.find_by(slug: "free")
    return unless free_plan
    subscriptions.create!(plan: free_plan, status: :active, started_at: Time.current)
  end

  def deactivating_admin?
    admin? && active_changed? && !active?
  end

  def at_least_one_active_admin
    return if User.where(admin: true, active: true).where.not(id: id).exists?

    errors.add(:base, "At least one active admin user must exist")
  end
end
