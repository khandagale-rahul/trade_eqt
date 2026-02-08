class Trade < ApplicationRecord
  belongs_to :order

  enum :transaction_type, { buy: 1, sell: 2 }, prefix: true

  validates :quantity, :price, :transaction_type, :traded_at, presence: true
  validates :quantity, numericality: { greater_than: 0 }
  validates :price, numericality: { greater_than: 0 }

  scope :today, -> { where("DATE(traded_at) = ?", Date.current) }
end
