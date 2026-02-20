# frozen_string_literal: true

class ApiLog
  include Mongoid::Document
  include Mongoid::Timestamps

  RETENTION_DAYS = {
    "error" => 90,
    "warn" => 60,
    "info" => 30
  }.freeze

  RESPONSE_BODY_MAX_SIZE = 16.kilobytes

  ENDPOINTS = %w[
    place_order modify_order cancel_order
    get_all_orders get_order_detail get_order_trades
    orders_charges get_positions user_equity_margins
    postback
  ].freeze

  # Direction
  field :direction, type: String # incoming / outgoing

  # Request
  field :request_method, type: String
  field :request_url, type: String
  field :request_headers, type: Hash, default: {}
  field :request_body, type: Hash, default: {}
  field :request_params, type: Hash, default: {}

  # Response
  field :response_status, type: Integer
  field :response_headers, type: Hash, default: {}
  field :response_body, type: String

  # Timing
  field :duration_ms, type: Float
  field :requested_at, type: Time

  # Classification
  field :service, type: String
  field :endpoint, type: String
  field :log_level, type: String # info / warn / error

  # Domain IDs (plain integers, no cross-DB relations)
  field :user_id, type: Integer
  field :strategy_id, type: Integer
  field :order_id, type: Integer
  field :api_config_id, type: Integer

  # Correlation
  field :correlation_id, type: String
  field :job_id, type: String

  # Error
  field :error_class, type: String
  field :error_message, type: String

  # Metadata
  field :tags, type: Array, default: []
  field :ip_address, type: String

  # TTL
  field :expires_at, type: Time

  # Indexes
  index({ created_at: -1 })
  index({ direction: 1, service: 1, created_at: -1 })
  index({ user_id: 1, created_at: -1 })
  index({ order_id: 1, created_at: -1 })
  index({ strategy_id: 1, created_at: -1 })
  index({ correlation_id: 1 })
  index({ service: 1, endpoint: 1, created_at: -1 })
  index({ expires_at: 1 }, { expire_after_seconds: 0 })

  # Callbacks
  before_create :classify_log_level
  before_create :set_expires_at
  before_create :truncate_response_body

  # Scopes
  scope :incoming, -> { where(direction: "incoming") }
  scope :outgoing, -> { where(direction: "outgoing") }
  scope :errors, -> { where(log_level: "error") }
  scope :warnings, -> { where(log_level: "warn") }
  scope :infos, -> { where(log_level: "info") }
  scope :for_service, ->(service) { where(service: service) }
  scope :for_endpoint, ->(endpoint) { where(endpoint: endpoint) }
  scope :for_user, ->(uid) { where(user_id: uid) }
  scope :for_order, ->(oid) { where(order_id: oid) }
  scope :for_strategy, ->(sid) { where(strategy_id: sid) }
  scope :recent, -> { order(created_at: :desc) }
  scope :date_range, ->(from, to) {
    criteria = all
    criteria = criteria.where(:created_at.gte => from) if from.present?
    criteria = criteria.where(:created_at.lte => to) if to.present?
    criteria
  }

  private

  def classify_log_level
    self.log_level = if error_class.present? || (response_status.present? && response_status >= 500)
      "error"
    elsif (response_status.present? && response_status >= 400) || (duration_ms.present? && duration_ms > 2000)
      "warn"
    else
      "info"
    end
  end

  def set_expires_at
    days = RETENTION_DAYS[log_level] || 30
    self.expires_at = Time.current + days.days
  end

  def truncate_response_body
    return unless response_body.present? && response_body.bytesize > RESPONSE_BODY_MAX_SIZE

    self.response_body = response_body.byteslice(0, RESPONSE_BODY_MAX_SIZE)
  end
end
