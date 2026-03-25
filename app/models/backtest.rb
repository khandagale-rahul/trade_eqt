class Backtest < ApplicationRecord
  belongs_to :user

  has_many :backtests_instruments, class_name: "Backtests::Instrument", dependent: :destroy
  has_many :instruments, through: :backtests_instruments
  has_many :trades, class_name: "Backtests::Trade", dependent: :destroy

  enum :position_type, { long: 1, short: 2 }
  enum :quantity_mode, { margin_based: 1, fixed: 2 }, prefix: true
  enum :status, { pending: 0, running: 1, completed: 2, failed: 3 }

  validates :name, :entry_rule, :exit_rule, :start_date, :end_date, presence: true

  validates :quantity,
            presence: true,
            numericality: { only_integer: true, greater_than_or_equal_to: 1 },
            if: :quantity_mode_fixed?

  validates :max_margin_per_order,
            presence: true,
            numericality: { greater_than: 0 },
            if: :quantity_mode_margin_based?

  validates :daily_max_entries,
            numericality: { only_integer: true, greater_than_or_equal_to: 1 },
            allow_nil: true

  validates :stop_loss_percentage,
            presence: true,
            numericality: { greater_than_or_equal_to: 0.1, less_than_or_equal_to: 5.0 },
            if: :stop_loss_enabled?

  validate :trailing_sl_requires_stop_loss
  validates :trail_percentage,
            presence: true,
            numericality: { greater_than_or_equal_to: 0.1, less_than_or_equal_to: 5.0 },
            if: :trailing_sl_enabled?
  validates :trail_step_percentage,
            numericality: { greater_than_or_equal_to: 0.1, less_than_or_equal_to: 5.0 },
            allow_nil: true,
            if: :trailing_sl_enabled?

  validate :end_date_after_start_date
  validate :validate_entry_rule, :validate_exit_rule

  accepts_nested_attributes_for :backtests_instruments

  def duration_seconds
    return nil unless started_at && completed_at
    completed_at - started_at
  end

  private

  def trailing_sl_requires_stop_loss
    return unless trailing_sl_enabled?
    errors.add(:trailing_sl_enabled, "requires Stop Loss to be enabled") unless stop_loss_enabled?
  end

  def end_date_after_start_date
    return unless start_date && end_date
    errors.add(:end_date, "must be after start date") if end_date <= start_date
  end

  def validate_entry_rule
    return unless changes.include?(:entry_rule)

    ast = TradingEngine::Rules::Parser.parse(entry_rule)
    TradingEngine::Rules::Validator.call(ast)
  rescue TradingEngine::Rules::ValidationError => e
    errors.add(:entry_rule, e.message)
  rescue StandardError
    errors.add(:entry_rule, "contains a syntax error")
  end

  def validate_exit_rule
    return unless changes.include?(:exit_rule)

    ast = TradingEngine::Rules::Parser.parse(exit_rule)
    TradingEngine::Rules::Validator.call(ast)
  rescue TradingEngine::Rules::ValidationError => e
    errors.add(:exit_rule, e.message)
  rescue StandardError
    errors.add(:exit_rule, "contains a syntax error")
  end
end
