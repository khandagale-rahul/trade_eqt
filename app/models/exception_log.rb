# frozen_string_literal: true

class ExceptionLog
  include Mongoid::Document
  include Mongoid::Timestamps

  RETENTION_DAYS = 90

  field :exception_class, type: String
  field :exception_message, type: String
  field :backtrace, type: Array, default: []
  field :extra, type: Hash, default: {}
  field :source, type: String
  field :environment, type: String
  field :occurred_at, type: Time
  field :date, type: Date
  field :count, type: Integer, default: 1
  field :expires_at, type: Time

  index({ created_at: -1 })
  index({ exception_class: 1, created_at: -1 })
  index({ exception_class: 1, exception_message: 1, date: 1 }, { unique: true })
  index({ expires_at: 1 }, { expire_after_seconds: 0 })

  scope :recent, -> { order(created_at: :desc) }
  scope :for_class, ->(klass) { where(exception_class: klass) }
  scope :date_range, ->(from, to) {
    criteria = all
    criteria = criteria.where(:occurred_at.gte => from) if from.present?
    criteria = criteria.where(:occurred_at.lte => to) if to.present?
    criteria
  }

  before_create :set_expires_at

  private

  def set_expires_at
    self.expires_at = Time.current + RETENTION_DAYS.days
  end
end
