class MarketIndex < ApplicationRecord
  enum :exchange, { nse: 1, bse: 2 }

  has_many :market_indices_instruments, class_name: "MarketIndices::Instrument", dependent: :delete_all
  has_many :instruments, through: :market_indices_instruments

  validates :title, presence: true
end
