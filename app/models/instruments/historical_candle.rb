class Instruments::HistoricalCandle < ApplicationRecord
  enum :interval, {
    "minute": 1,
    "3minute": 2,
    "5minute": 3,
    "10minute": 4,
    "15minute": 5,
    "30minute": 6,
    "60minute": 7,
    "day": 8
  }, prefix: :interval, validate: true

  belongs_to :instrument

  validates :open,
            :high,
            :low,
            :close,
            :timestamp,
            :volume,
            presence: true

  scope :todays, -> { where(timestamp: Date.today.beginning_of_day..Date.today.end_of_day) }
end
