class Backtests::Instrument < ApplicationRecord
  belongs_to :backtest
  belongs_to :instrument
end
