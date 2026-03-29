class Order < ApplicationRecord
  has_paper_trail

  belongs_to :user
  belongs_to :instrument
  belongs_to :api_configuration
  belongs_to :strategy, optional: true
  belongs_to :strategies_execution, class_name: "Strategies::Execution", optional: true
  belongs_to :rule_executions_instrument, class_name: "RuleExecutions::Instrument", optional: true
  belongs_to :parent_order, class_name: "Order", optional: true

  has_many :child_orders, class_name: "Order", foreign_key: :parent_order_id, dependent: :nullify
  has_many :status_histories, class_name: "Orders::StatusHistory", dependent: :destroy
  has_many :trades, dependent: :destroy
  has_many :order_notifications, as: :notifiable, class_name: "OrderNotification", dependent: :destroy
  has_one :charge, class_name: "Orders::Charge", dependent: :destroy

  enum :transaction_type, { buy: 1, sell: 2 }, prefix: true
  enum :order_type, { market: 1, limit: 2, sl: 3, sl_m: 4 }, prefix: true
  enum :product_type, { intraday: 1 }, prefix: true # delivery: 2
  enum :validity, { day: 1, ioc: 2 }, prefix: true # , ttl: 3
  enum :exchange, { nse: 1, bse: 2 }, prefix: true

  validates :transaction_type, :order_type, :product_type, :quantity, :exchange, :validity, presence: true
  validates :quantity, numericality: { greater_than: 0, only_integer: true }
  validates :price, presence: true, if: :requires_price?
  validates :trigger_price, presence: true, if: :requires_trigger_price?
  validates :disclosed_quantity, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :tag, length: { maximum: 20 }

  scope :active, -> { where(status: %w[pending placed open trigger_pending]) }
  scope :completed, -> { where(status: "completed") }
  scope :failed, -> { where(status: %w[rejected cancelled]) }
  scope :not_failed, -> { where.not(status: %w[rejected cancelled]) }
  scope :for_strategy, ->(strategy_id) { where(strategy_id: strategy_id) }
  scope :today, -> { where(created_at: Time.zone.now.beginning_of_day..Time.zone.now.end_of_day) }

  after_commit :record_status_change, on: :update, if: :saved_change_to_status?
  after_commit :schedule_sl_adjustment_if_filled, on: :update,
               if: -> { saved_change_to_filled_quantity? || saved_change_to_status? }
  after_commit :cancel_parent_entry_if_exit_completed, on: :update,
               if: -> { saved_change_to_status? && completed? && exit_order? }
  after_commit :cancel_orphaned_sl_if_entry_cancelled, on: :update,
               if: -> { saved_change_to_status? && cancelled? && entry_order? }
  after_commit :trigger_residual_exit_if_needed, on: :update,
               if: -> { saved_change_to_status? && completed? && exit_order? && stop_loss? }

  def pending?         = status == "pending"
  def placed?          = status == "placed"
  def open?            = status == "open"
  def trigger_pending? = status == "trigger_pending"
  def completed?       = status == "completed"
  def rejected?        = status == "rejected"
  def cancelled?       = status == "cancelled"

  def fully_filled?
    filled_quantity == quantity
  end

  def partially_filled?
    filled_quantity.positive? && filled_quantity < quantity
  end

  def broker_name
    api_configuration.api_name
  end

  def paired_order
    parent_order || child_orders.first
  end

  def entry_order?
    parent_order_id.nil?
  end

  def exit_order?
    parent_order_id.present?
  end

  def realized_pnl
    return nil unless paired_order

    buy_order = transaction_type_buy? ? self : paired_order
    sell_order = transaction_type_sell? ? self : paired_order

    return nil unless buy_order.average_price&.positive? && sell_order.average_price&.positive?

    pnl_quantity = [ buy_order.filled_quantity, sell_order.filled_quantity ].min
    (sell_order.average_price - buy_order.average_price) * pnl_quantity
  end

  def net_pnl
    gross = realized_pnl
    return nil unless gross

    own_charges = charge&.total || 0
    paired_charges = paired_order&.charge&.total || 0
    gross - own_charges - paired_charges
  end

  private

  def requires_price?
    order_type_limit? || order_type_sl?
  end

  def requires_trigger_price?
    order_type_sl_m? || order_type_sl?
  end

  def schedule_sl_adjustment_if_filled
    return unless entry_order?
    return unless filled_quantity.positive?
    return unless strategy&.stop_loss_active?

    Orders::AdjustExitQuantityJob.perform_async(id)
  end

  def cancel_parent_entry_if_exit_completed
    return unless parent_order&.status&.in?(%w[placed open trigger_pending])
    return unless strategy&.active_mode?

    Orders::CancelParentEntryJob.perform_async(id)
  end

  def trigger_residual_exit_if_needed
    return unless strategy&.live?

    Orders::PlaceResidualExitJob.perform_async(id)
  end

  def cancel_orphaned_sl_if_entry_cancelled
    return unless filled_quantity.positive?
    return unless strategy&.stop_loss_active?

    Orders::CancelOrphanedSlJob.perform_async(id)
  end

  def record_status_change
    status_histories.create!(
      from_status: saved_change_to_status.first,
      to_status: status,
      status_message: status_message,
      changed_at: status_changed_at || Time.current
    )
  end
end
