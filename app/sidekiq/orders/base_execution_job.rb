class Orders::BaseExecutionJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :order_processing
  sidekiq_options backtrace: true

  def perform(execution_id, rule_execution_id, instrument_ids)
    log_job_start(execution_id: execution_id, instrument_count: instrument_ids.size)
    start_time = Time.zone.now

    execution = Strategies::Execution.find(execution_id)
    strategy = execution.strategy
    api_config = strategy.api_configuration

    if strategy.live?
      unless api_config&.oauth_authorized?
        job_logger.warn({ message: "No active API configuration", strategy_id: strategy.id })
        return
      end

      if api_config.token_expired?
        job_logger.warn({ message: "API token expired", strategy_id: strategy.id })
        notify_token_expiry(strategy, api_config)
        return
      end
    end

    orders = order_creator.call(
      execution: execution,
      strategy: strategy,
      rule_execution_id: rule_execution_id,
      instrument_ids: instrument_ids
    )

    orders_placed = 0
    orders_failed = 0

    if strategy.live?
      orders.each do |order|
        if place_order(order)
          orders_placed += 1
        else
          orders_failed += 1
        end
      end
    elsif strategy.simulation?
      Orders::Simulation::FillService.call(orders: orders, api_config: api_config)
      orders_placed = orders.size
    end

    log_job_end(start_time: start_time, orders_created: orders.size, orders_placed: orders_placed, orders_failed: orders_failed)
  rescue => e
    log_job_error(e, execution_id: execution_id)
    raise
  end

  private

  def order_creator
    raise NotImplementedError, "#{self.class} must implement #order_creator"
  end

  def notify_token_expiry(strategy, api_config)
    user = strategy.user
    return unless user.telegram_notification_enabled?

    redis_key = "token_expiry_notified:#{api_config.id}:#{Date.current}"
    return unless TradeEqt.redis.set(redis_key, "1", nx: true, ex: 24 * 60 * 60)

    OrderNotification.create!(
      notifiable: strategy,
      recipient: user,
      message: "API token expired for strategy '#{strategy.name}'. Orders cannot be placed until you re-authenticate with Zerodha."
    )
  rescue => e
    job_logger.error({ message: "Failed to send token expiry notification", strategy_id: strategy.id, error: e.message })
  end

  def place_order(order)
    ::Orders::PlaceService.call(order: order)
    true
  rescue ::Orders::PlaceService::PlacementError => e
    job_logger.error({ message: "Order placement failed", order_id: order.id, error: e.message })
    Sentry.capture_exception(e) if defined?(Sentry)
    false
  rescue => e
    if order.pending?
      order.update(status: "rejected", status_message: "Internal error: #{e.message}", status_changed_at: Time.current)
    end
    job_logger.error({ message: "Unexpected placement error", order_id: order.id, error: e.message })
    Sentry.capture_exception(e) if defined?(Sentry)
    false
  end
end
