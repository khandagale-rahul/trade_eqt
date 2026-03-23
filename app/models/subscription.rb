class Subscription < ApplicationRecord
  belongs_to :user
  belongs_to :plan, counter_cache: true

  enum :status, { active: 0, trialing: 1, expired: 2, cancelled: 3 }

  validates :started_at, presence: true

  scope :current, -> { where(status: [ :active, :trialing ]) }
end
