class Orders::StatusHistory < ApplicationRecord
  belongs_to :order

  validates :to_status, :changed_at, presence: true
end
