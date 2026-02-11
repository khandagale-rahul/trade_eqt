class Instrument < ApplicationRecord
  enum :status, { active: 1 }, default: :active

  has_many :instruments_exchanges, class_name: "Instruments::Exchange", dependent: :delete_all
  has_many :instruments_brokers, class_name: "Instruments::Broker", dependent: :delete_all
  has_many :historical_candles, class_name: "Instruments::HistoricalCandle", dependent: :delete_all
  has_many :orders, dependent: :restrict_with_error

  def self.ransackable_attributes(auth_object = nil)
    %w[name symbol]
  end

  scope :mis_eligible, -> { where(mis_eligible: true) }
  scope :mis_ineligible, -> { where(mis_eligible: false) }
  scope :tradeable, -> { active.mis_eligible }

  def self.available_for_trading
    tradeable
  end
end
