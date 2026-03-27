class Notification < ApplicationRecord
  include PublicIdentifiable

  belongs_to :recipient, polymorphic: true, optional: true
  belongs_to :notifiable, polymorphic: true

  validates :status,
            :message,
            presence: true

  include AASM
  aasm column: :status do
    state :pending, initial: true
    state :sent

    event :mark_as_sent do
      transitions from: :pending, to: :sent
    end
  end

  after_commit :dispatch, on: :create

  scope :today, -> { where(created_at: Time.zone.now.beginning_of_day..Time.zone.now.end_of_day) }

  private

  def dispatch
    Notifications::DispatchService.call(notification: self)
  end
end
