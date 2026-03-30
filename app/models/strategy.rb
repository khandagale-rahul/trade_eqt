class Strategy < ApplicationRecord
  include PublicIdentifiable
  include AASM
  has_paper_trail

  belongs_to :user
  belongs_to :screener, optional: true
  belongs_to :api_configuration, optional: true

  enum :entry_order_type, Order.order_types, prefix: true
  enum :exit_order_type, Order.order_types, prefix: true
  enum :product_type, Order.product_types, prefix: true
  enum :position_type, { long: 1, short: 2 }
  enum :quantity_mode, { margin_based: 1, fixed: 2, margin_capped: 3 }, prefix: true

  has_one :pre_rule_execution, -> { where(system_tag: "pre_rule", executed_raw_rule: "na") },
          class_name: "RuleExecution",
          as: :source,
          dependent: :destroy

  has_one :todays_execution, -> { where("DATE(initiated_at) = ?", Date.current) },
          class_name: "Strategies::Execution",
          dependent: :destroy

  has_many :executions, class_name: "Strategies::Execution", dependent: :destroy
  has_many :orders, dependent: :nullify

  accepts_nested_attributes_for :pre_rule_execution

  scope :active_for_execution, -> { where(status: [ :simulation, :live ]) }

  aasm column: :status do
    state :draft, initial: true
    state :simulation, :live, :inactive

    event :go_simulation do
      transitions from: [ :draft, :inactive, :live ], to: :simulation
    end

    event :go_live do
      transitions from: [ :draft, :inactive, :simulation ], to: :live
    end

    event :deactivate do
      transitions from: [ :simulation, :live ], to: :inactive
    end
  end

  validates :screener_id,
            :run_screener_at,
            presence: true,
            if: :is_screener_based?
  validates :pre_rule_execution,
            presence: true,
            if: :is_custom?
  validates :api_configuration,
            presence: true,
            if: :active_mode?
  validates :quantity,
            presence: true,
            numericality: { greater_than: 0, only_integer: true },
            if: -> { active_mode? && (quantity_mode_fixed? || quantity_mode_margin_capped?) }
  validates :max_margin_per_order,
            presence: true,
            if: -> { active_mode? && (quantity_mode_margin_based? || quantity_mode_margin_capped?) }
  validates :max_margin_per_order,
            numericality: { greater_than: 0 },
            allow_nil: true
  validates :entry_order_type,
            :exit_order_type,
            :product_type,
            presence: true,
            if: :active_mode?
  validates :stop_loss_percentage,
            presence: true,
            numericality: { greater_than_or_equal_to: 0.1, less_than_or_equal_to: 5.0 },
            if: :stop_loss_enabled?
  validates :trail_percentage,
            presence: true,
            numericality: { greater_than_or_equal_to: 0.1, less_than_or_equal_to: 5.0 },
            if: :trailing_sl_enabled?
  validates :trail_step_percentage,
            numericality: { greater_than_or_equal_to: 0.1, less_than_or_equal_to: 5.0 },
            allow_nil: true,
            if: :trailing_sl_enabled?
  validate :trailing_sl_requires_stop_loss

  validates :entry_rule, :exit_rule, presence: true

  validates :daily_max_entry,
            numericality: { greater_than: 0, only_integer: true }
  validate :validate_entry_rule,
           :validate_exit_rule
  validate :validate_api_configuration_belongs_to_user
  validate :validate_daily_max_entry_within_plan_limit

  before_save :clear_redundant_pre_scan_data, :clear_redundant_quantity_data

  def active_mode?
    simulation? || live?
  end

  # True when SL logic should run — both live and simulation modes.
  # Live executes SL via broker API; simulation manages state locally.
  def stop_loss_active?
    active_mode? && stop_loss_enabled?
  end

  # True when trailing SL logic should run — both live and simulation modes.
  def trailing_sl_active?
    active_mode? && stop_loss_enabled? && trailing_sl_enabled?
  end

  def entry_transaction_type
    long? ? "buy" : "sell"
  end

  def exit_transaction_type
    long? ? "sell" : "buy"
  end

  def is_custom?
    pre_scan_type == "custom"
  end

  def is_screener_based?
    pre_scan_type == "screener_based"
  end

  def instruments_to_scan
    if is_custom?
      pre_rule_execution.instruments
    elsif is_screener_based?
      screener.instruments
    else
      Instrument.none
    end.available_for_trading
  end

  private

  def validate_entry_rule
    return unless changes.include?(:entry_rule)

    validate_rule(entry_rule, rule_type: :entry)
  rescue => e
    errors.add(:entry_rule, e.message || "is not following Guidelines")
  end

  def validate_exit_rule
    return unless changes.include?(:exit_rule)

    validate_rule(exit_rule, rule_type: :exit)
  rescue => e
    errors.add(:exit_rule, e.message || "is not following Guidelines")
  end

  def validate_rule(raw_rules, rule_type: nil)
    ast = TradingEngine::Rules::Parser.parse(raw_rules)
    TradingEngine::Rules::Validator.call(ast, rule_type: rule_type)
  end

  def clear_redundant_pre_scan_data
    if is_custom?
      self.screener_id = nil
      self.run_screener_at = nil
    elsif is_screener_based?
      self.pre_rule_execution = nil
    end
  end

  def clear_redundant_quantity_data
    if quantity_mode_fixed?
      self.max_margin_per_order = nil
    elsif quantity_mode_margin_based?
      self.quantity = nil
    end
    # margin_capped keeps both
  end

  def trailing_sl_requires_stop_loss
    return unless trailing_sl_enabled?
    return if stop_loss_enabled?

    errors.add(:trailing_sl_enabled, "requires Stop Loss to be enabled")
  end

  def validate_api_configuration_belongs_to_user
    return unless api_configuration.present?
    return if api_configuration.user_id == user_id

    errors.add(:api_configuration, "must belong to the same user")
  end

  def validate_daily_max_entry_within_plan_limit
    return unless changes.include?(:daily_max_entry)
    return unless user.present?

    plan = user.current_plan
    return if plan.unlimited_orders_per_day?

    if daily_max_entry > plan.max_orders_per_day
      errors.add(:daily_max_entry, "cannot exceed your plan's daily order limit of #{plan.max_orders_per_day}")
    end
  end
end
