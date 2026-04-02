class PageVisit < ApplicationRecord
  belongs_to :user, optional: true
  belongs_to :session, optional: true

  scope :today, -> { where(created_at: Time.current.beginning_of_day..) }
  scope :last_n_days, ->(n) { where(created_at: n.days.ago..) }
end
