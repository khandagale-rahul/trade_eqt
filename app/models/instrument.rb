class Instrument < ApplicationRecord
  include InstrumentConcern

  enum :status, { active: 1 }, default: :active

  has_many :instruments_exchanges, class_name: "Instruments::Exchange", dependent: :delete_all
  has_many :instruments_brokers, class_name: "Instruments::Broker", dependent: :delete_all
  has_many :historical_candles, class_name: "Instruments::HistoricalCandle", dependent: :delete_all
end
