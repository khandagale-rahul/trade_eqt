class Instrument < ApplicationRecord
  include PublicIdentifiable

  enum :status, { active: 1, inactive: 2 }, default: :active
  enum :exchange, { nse: 1, bse: 2 }

  has_many :historical_candles, class_name: "Instruments::HistoricalCandle", dependent: :delete_all
  has_many :orders, dependent: :restrict_with_error
  has_many :market_indices_instruments, class_name: "MarketIndices::Instrument", dependent: :delete_all
  has_many :market_indices, through: :market_indices_instruments, source: :market_index

  def self.ransackable_attributes(auth_object = nil)
    %w[name symbol]
  end

  scope :mis_eligible, -> { where(mis_eligible: true) }
  scope :mis_ineligible, -> { where(mis_eligible: false) }
  scope :tradeable, -> { active.mis_eligible }

  def self.available_for_trading
    where.not(zerodha_token: nil)
  end
end
