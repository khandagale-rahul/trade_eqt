class Instruments::Broker < ApplicationRecord
  enum :broker, { zerodha: 1 }
  enum :exchange, { nse: 1, bse: 2 }

  belongs_to :instrument
  validates :token,
            :broker,
            :exchange,
            presence: true
end
