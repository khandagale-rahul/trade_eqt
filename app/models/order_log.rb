# frozen_string_literal: true

class OrderLog
  include Mongoid::Document
  include Mongoid::Timestamps

  RETENTION_DAYS = 7

  EVENT_TYPES = %w[
    order_created
    order_placed
    order_reconciled
    placement_failed
    order_cancelled
    order_modified
    sl_created
    sl_placed
    sl_converted_to_market
    broker_postback
    trades_synced
    charges_synced
    error
  ].freeze

  ORDER_ROLES = %w[entry sl exit].freeze

  # Domain IDs (plain integers, no cross-DB relations)
  field :order_id, type: Integer
  field :user_id, type: Integer
  field :strategy_id, type: Integer

  # Denormalized for display (avoids PG joins)
  field :instrument_symbol, type: String
  field :instrument_exchange, type: String
  field :order_role, type: String   # entry / sl / exit

  # TTL
  field :expires_at, type: Time

  embeds_many :events, class_name: "OrderLog::Event"

  # Indexes
  index({ order_id: 1 }, { unique: true })
  index({ user_id: 1, created_at: -1 })
  index({ strategy_id: 1, created_at: -1 })
  index({ expires_at: 1 }, { expire_after_seconds: 0 })

  # Callbacks
  before_create :set_expires_at

  # Scopes
  scope :for_order, ->(oid) { where(order_id: oid) }
  scope :for_orders, ->(ids) { where(:order_id.in => ids) }
  scope :for_user, ->(uid) { where(user_id: uid) }

  private

  def set_expires_at
    self.expires_at = Time.current + RETENTION_DAYS.days
  end
end
