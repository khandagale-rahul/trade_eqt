class Backtests::Trade < ApplicationRecord
  belongs_to :backtest
  belongs_to :instrument, class_name: "::Instrument", foreign_key: :instrument_id

  enum :exit_reason,   { exit_rule: 1, stop_loss: 2, trailing_sl: 3, end_of_backtest: 4 }
  enum :position_type, { long: 1, short: 2 }

  scope :winners, -> { where("pnl > 0") }
  scope :losers,  -> { where("pnl < 0") }
  scope :closed,  -> { where.not(exit_timestamp: nil) }
end
