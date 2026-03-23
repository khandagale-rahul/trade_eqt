class Plan < ApplicationRecord
  has_many :subscriptions, dependent: :restrict_with_error

  validates :name, :slug, presence: true
  validates :slug, uniqueness: true
  validates :max_strategies, :max_live_strategies, :max_simulation_strategies,
            :max_screeners, :max_api_configurations, :max_orders_per_day,
            :historical_data_days, :max_screener_scans, :max_screener_scan_interval,
            numericality: { only_integer: true }

  scope :active, -> { where(active: true) }
  scope :ordered, -> { order(:sort_order) }

  def self.free
    find_by!(slug: "free")
  end

  def unlimited_strategies?
    max_strategies == -1
  end

  def unlimited_live_strategies?
    max_live_strategies == -1
  end

  def unlimited_simulation_strategies?
    max_simulation_strategies == -1
  end

  def unlimited_screeners?
    max_screeners == -1
  end

  def unlimited_api_configurations?
    max_api_configurations == -1
  end

  def unlimited_orders_per_day?
    max_orders_per_day == -1
  end

  def unlimited_historical_data?
    historical_data_days == -1
  end

  def unlimited_screener_scans?
    max_screener_scans == -1
  end
end
