class Backtests::Trade < ApplicationRecord
  self.table_name = "backtests_trades"

  belongs_to :backtest
  belongs_to :instrument, class_name: "::Instrument"

  enum :position_type, { long: 1, short: 2 }
  enum :exit_reason, { rule: 1, stop_loss: 2, end_of_data: 3 }
end
