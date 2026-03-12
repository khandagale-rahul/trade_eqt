class TradingDay < ApplicationRecord
  validates :date, presence: true, uniqueness: true
  validates :active, inclusion: { in: [ true, false ] }
  validates :category, presence: true

  enum :category, {
    regular: 0,
    holiday: 1,
    special_session: 2
  }

  scope :active, -> { where(active: true) }
  scope :inactive, -> { where(active: false) }
  scope :for_date, ->(date) { where(date: date.to_date) }
  scope :upcoming, -> { where("date >= ?", Date.current).order(:date) }
  scope :past, -> { where("date < ?", Date.current).order(date: :desc) }

  # Check if specific date is a trading day
  def self.open?(date = Date.current)
    exception = find_by(date: date.to_date)
    return exception.active if exception.present?

    # Default: Monday-Friday active, Saturday-Sunday inactive
    date.to_date.wday.between?(1, 5)
  end

  # Check if current time is within active trading session
  def self.active?(time: Time.zone.now, start_time: nil, end_time: nil)
    # Check if date is a trading day
    return false unless open?(time.to_date)

    # Check if time is within trading hours
    start_time = start_time || time.change(hour: 9, min: 15)
    end_time = end_time || time.change(hour: 15, min: 30)

    time.between?(start_time, end_time)
  end

  def self.recent_trading_day
    (1..7).each do |n|
      d = n.days.ago.to_date
      return d if TradingDay.open?(d)
    end
    Date.current
  end
end
