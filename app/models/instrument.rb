class Instrument < ApplicationRecord
  enum :status, { active: 1 }, default: :active

  has_many :instruments_exchanges, class_name: "Instruments::Exchange", dependent: :destroy
  has_many :instruments_brokers, class_name: "Instruments::Broker", dependent: :destroy
end
