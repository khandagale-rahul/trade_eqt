class ApiConfiguration < ApplicationRecord
  include PublicIdentifiable

  belongs_to :user

  has_many :orders, dependent: :restrict_with_error
  has_many :strategies, dependent: :nullify

  encrypts :api_key
  encrypts :api_secret
  encrypts :access_token

  enum :api_name, { zerodha: 1 }

  validates :api_name, presence: true, uniqueness: { scope: :user_id, message: "has already been taken" }
  validates :api_key, presence: true
  validates :api_secret, presence: true

  scope :active, -> {
    where("api_configurations.token_expires_at >= ?", Time.zone.now)
    .where.not(oauth_authorized_at: nil)
    .where.not(access_token: nil)
  }

  scope :for_admin, -> {
    joins(:user).where(users: { admin: true, active: true })
  }

  def oauth_authorized?
    oauth_authorized_at.present? && access_token.present?
  end

  def token_expired?
    return true if token_expires_at.blank?
    token_expires_at < Time.current
  end

  def requires_reauthorization?
    !oauth_authorized? || token_expired?
  end

  def oauth_status
    return "Not Authorized" unless oauth_authorized?
    return "Token Expired" if token_expired?
    "Authorized"
  end

  def oauth_status_badge_class
    return "bg-secondary" unless oauth_authorized?
    return "bg-danger" if token_expired?
    "bg-success"
  end

  def generate_redirect_url
    return nil unless api_name.present?
    "#{Rails.application.credentials.host_url}/#{api_name}/oauth/callback"
  end

  def generate_postback_url
    postback_base_url = Rails.application.credentials.host_url
    return nil unless postback_base_url.present?

    "#{postback_base_url}/#{api_name}/postback/#{user.public_uid}"
  end
end
