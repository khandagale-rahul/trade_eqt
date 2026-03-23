module Plannable
  extend ActiveSupport::Concern

  def can_create_strategy?
    plan = current_plan
    return true if plan.unlimited_strategies?
    strategies.count < plan.max_strategies
  end

  def can_create_live_strategy?
    plan = current_plan
    return true if plan.unlimited_live_strategies?
    strategies.where(status: :live).count < plan.max_live_strategies
  end

  def can_create_simulation_strategy?
    plan = current_plan
    return true if plan.unlimited_simulation_strategies?
    strategies.where(status: :simulation).count < plan.max_simulation_strategies
  end

  def can_create_screener?
    plan = current_plan
    return true if plan.unlimited_screeners?
    screeners.count < plan.max_screeners
  end

  def can_create_api_configuration?
    plan = current_plan
    return true if plan.unlimited_api_configurations?
    api_configurations.count < plan.max_api_configurations
  end

  def can_scan_screener?
    plan = current_plan
    return true if plan.unlimited_screener_scans?
    window = Time.now.to_i / (plan.max_screener_scan_interval * 60)
    Rails.cache.read("screener_scans:#{id}:#{window}").to_i < plan.max_screener_scans
  end

  def increment_screener_scan_count!
    plan = current_plan
    return if plan.unlimited_screener_scans?
    window = Time.now.to_i / (plan.max_screener_scan_interval * 60)
    cache_key = "screener_scans:#{id}:#{window}"
    new_count = Rails.cache.read(cache_key).to_i + 1
    Rails.cache.write(cache_key, new_count, expires_in: plan.max_screener_scan_interval.minutes)
  end

  def can_place_order_today?
    plan = current_plan
    return true if plan.unlimited_orders_per_day?
    orders.today.count < plan.max_orders_per_day
  end

  def historical_data_days
    current_plan.historical_data_days
  end

  def notifications_enabled?
    current_plan.notifications_enabled
  end

  def telegram_notifications_enabled?
    current_plan.telegram_notifications_enabled
  end

  def email_notifications_enabled?
    current_plan.email_notifications_enabled
  end

  def push_notifications_enabled?
    current_plan.push_notifications_enabled
  end

  def on_free_plan?
    current_plan.slug == "free"
  end

  def on_plan?(slug)
    current_plan.slug == slug.to_s
  end
end
