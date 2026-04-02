class Backtest < ApplicationRecord
  belongs_to :user

  has_many :backtests_instruments, class_name: "Backtests::Instrument", dependent: :destroy
  has_many :instruments, through: :backtests_instruments
  has_many :trades, class_name: "Backtests::Trade", dependent: :destroy

  enum :status,        { pending: 0, running: 1, completed: 2, failed: 3 }
  enum :position_type, { long: 1, short: 2 }
  enum :quantity_mode, { margin_based: 1, fixed: 2, margin_capped: 3 }, prefix: true

  validates :name, :start_date, :end_date, :entry_rule, :position_type, :quantity_mode, presence: true
  validates :quantity,
            presence: true,
            numericality: { greater_than: 0, only_integer: true },
            if: -> { quantity_mode_fixed? || quantity_mode_margin_capped? }
  validates :max_margin_per_order,
            presence: true,
            numericality: { greater_than: 0 },
            if: -> { quantity_mode_margin_based? || quantity_mode_margin_capped? }
  validates :stop_loss_percentage,
            presence: true,
            numericality: { greater_than_or_equal_to: 0.1, less_than_or_equal_to: 100.0 },
            if: :stop_loss_enabled?
  validates :trail_percentage,
            presence: true,
            numericality: { greater_than_or_equal_to: 0.1, less_than_or_equal_to: 100.0 },
            if: :trailing_sl_enabled?
  validates :trail_step_percentage,
            numericality: { greater_than_or_equal_to: 0.1, less_than_or_equal_to: 100.0 },
            allow_nil: true,
            if: :trailing_sl_enabled?
  validates :daily_max_entries,
            numericality: { greater_than: 0, only_integer: true },
            allow_nil: true
  validate  :end_date_after_start_date
  validate  :trailing_sl_requires_stop_loss
  validate  :validate_entry_rule
  validate  :validate_exit_rule

  def entry_transaction_type
    long? ? "buy" : "sell"
  end

  def exit_transaction_type
    long? ? "sell" : "buy"
  end

  private

  def end_date_after_start_date
    return unless start_date && end_date
    errors.add(:end_date, "should not be less than start date") if end_date < start_date
  end

  def trailing_sl_requires_stop_loss
    return unless trailing_sl_enabled?
    return if stop_loss_enabled?
    errors.add(:trailing_sl_enabled, "requires Stop Loss to be enabled")
  end

  def validate_entry_rule
    return if entry_rule.blank?
    return unless new_record? || changes.include?(:entry_rule)
    ast = TradingEngine::Rules::Parser.parse(entry_rule)
    TradingEngine::Rules::Validator.call(ast)
  rescue => e
    errors.add(:entry_rule, e.message.presence || "is not valid")
  end

  def validate_exit_rule
    return if exit_rule.blank?
    return unless new_record? || changes.include?(:exit_rule)
    ast = TradingEngine::Rules::Parser.parse(exit_rule)
    TradingEngine::Rules::Validator.call(ast, rule_type: :exit)
  rescue => e
    errors.add(:exit_rule, e.message.presence || "is not valid")
  end
end
