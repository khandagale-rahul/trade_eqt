class Backtest < ApplicationRecord
  belongs_to :user

  has_many :backtests_instruments, class_name: "Backtests::Instrument", dependent: :destroy
  has_many :instruments, through: :backtests_instruments
  has_many :trades, class_name: "Backtests::Trade", dependent: :destroy

  enum :position_type, { long: 1, short: 2 }
  enum :status, { pending: 0, running: 1, completed: 2, failed: 3 }

  validates :name, :entry_rule, :exit_rule, :start_date, :end_date, presence: true
  validates :stop_loss_percentage,
            presence: true,
            numericality: { greater_than_or_equal_to: 1.0, less_than_or_equal_to: 5.0 },
            if: :stop_loss_enabled?
  validate :end_date_after_start_date
  validate :validate_entry_rule, :validate_exit_rule

  accepts_nested_attributes_for :backtests_instruments

  def duration_seconds
    return nil unless started_at && completed_at
    completed_at - started_at
  end

  private

  def end_date_after_start_date
    return unless start_date && end_date
    errors.add(:end_date, "must be after start date") if end_date <= start_date
  end

  def validate_entry_rule
    return unless changes.include?(:entry_rule)

    validate_rule(entry_rule)
  rescue StandardError
    errors.add(:entry_rule, "is not following Guidelines")
  end

  def validate_exit_rule
    return unless changes.include?(:exit_rule)

    validate_rule(exit_rule)
  rescue StandardError
    errors.add(:exit_rule, "is not following Guidelines")
  end

  def validate_rule(raw_rules)
    ast = TradingEngine::Rules::Parser.parse(raw_rules)
    TradingEngine::Rules::Validator.call(ast)
  end
end
