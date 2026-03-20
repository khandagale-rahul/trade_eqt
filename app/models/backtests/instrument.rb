class Backtests::Instrument < ApplicationRecord
  self.table_name = "backtests_instruments"

  belongs_to :backtest
  belongs_to :instrument, class_name: "::Instrument"
end
