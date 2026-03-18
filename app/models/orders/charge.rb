class Orders::Charge < ApplicationRecord
  belongs_to :order

  validates :transaction_tax_type, presence: true, inclusion: { in: %w[stt ctt] }
  validates :total, numericality: { greater_than_or_equal_to: 0 }
end
