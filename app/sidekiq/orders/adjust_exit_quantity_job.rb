class Orders::AdjustExitQuantityJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :order_processing
  sidekiq_options retry: 3, backtrace: true

  MAX_PLACED_RETRIES = 20

  def perform(entry_order_id, custom_retries_count = 0)
    if custom_retries_count > MAX_PLACED_RETRIES
      job_logger.error({ message: "Max retries(#{MAX_PLACED_RETRIES}) exceeded for placed SL order", entry_order_id: entry_order_id })
      return
    end

    entry_order = Order.find(entry_order_id)

    unless eligible?(entry_order)
      job_logger.info({ message: "Skipping — not eligible", order_id: entry_order_id })
      return
    end

    if completed_exit_exists?(entry_order)
      job_logger.info({ message: "Skipping — completed exit already exists", order_id: entry_order_id })
      return
    end

    sl_order = find_active_sl_order(entry_order)

    if sl_order.nil?
      create_and_place_sl(entry_order)
      # Reload so we see any fills that arrived while the SL was being created/placed.
      # Without this, entry_order still carries the filled_quantity from when this job
      # started, and adjust_sl_quantity would be a no-op even if more fills arrived.
      entry_order.reload
      sl_order = find_active_sl_order(entry_order)
      adjust_sl_quantity(sl_order, entry_order, custom_retries_count) if sl_order
    else
      adjust_sl_quantity(sl_order, entry_order, custom_retries_count)
    end
  rescue ActiveRecord::RecordNotFound
    job_logger.warn({ message: "Order not found", order_id: entry_order_id })
  rescue => e
    log_job_error(e, order_id: entry_order_id)
    raise
  end

  private

  def eligible?(order)
    order.entry_order? &&
      !order.cancelled? &&
      order.filled_quantity.positive? &&
      order.strategy&.stop_loss_active?
  end

  def completed_exit_exists?(entry_order)
    return false unless entry_order.strategies_execution

    entry_order.strategies_execution.exit_orders
      .where(instrument_id: entry_order.instrument_id, status: "completed")
      .exists?
  end

  def find_active_sl_order(entry_order)
    return nil unless entry_order.strategies_execution

    entry_order.strategies_execution.exit_orders
      .where(instrument_id: entry_order.instrument_id, stop_loss: true)
      .where(status: %w[pending placed open trigger_pending])
      .first
  end

  def create_and_place_sl(entry_order)
    sl_order = Orders::StopLossOrderCreator.call(entry_order: entry_order)
    return unless sl_order

    Orders::OrderLogger.log(
      order:      sl_order,
      event_type: "sl_created",
      source:     "Orders::AdjustExitQuantityJob",
      message:    "Stop-loss order created — #{sl_order.transaction_type.upcase} #{sl_order.quantity} #{sl_order.instrument.symbol}",
      data:       {
        order_type:    sl_order.order_type,
        quantity:      sl_order.quantity,
        price:         sl_order.price,
        trigger_price: sl_order.trigger_price,
        entry_order_id: entry_order.id
      }
    )

    if entry_order.strategy&.simulation?
      sl_order.update!(status: "trigger_pending", status_changed_at: Time.current)
      job_logger.info({ message: "SL order created (simulation, trigger_pending)", entry_order_id: entry_order.id, sl_order_id: sl_order.id })
    else
      Orders::PlaceService.call(order: sl_order)
      job_logger.info({ message: "SL order created and placed", entry_order_id: entry_order.id, sl_order_id: sl_order.id })
    end

    seed_trailing_hwm(sl_order, entry_order) if entry_order.strategy&.trailing_sl_active?
  rescue Orders::PlaceService::PlacementError => e
    job_logger.error({ message: "SL placement failed — broker rejected", entry_order_id: entry_order.id, error: e.message })
    ExceptionNotifier.notify(e)
  end

  def adjust_sl_quantity(sl_order, entry_order, placed_retry_count = 0)
    new_quantity = entry_order.filled_quantity
    return if sl_order.quantity == new_quantity

    if entry_order.strategy&.simulation?
      sl_order.update!(quantity: new_quantity)
      job_logger.info({ message: "SL quantity updated locally (simulation)", sl_order_id: sl_order.id, quantity: new_quantity })
      return
    end

    if sl_order.pending?
      sl_order.update!(quantity: new_quantity)
      job_logger.info({ message: "SL quantity updated locally (pending)", sl_order_id: sl_order.id, quantity: new_quantity })
    elsif sl_order.open? || sl_order.trigger_pending?
      Orders::ModifyService.call(order: sl_order, params: { quantity: new_quantity })
      job_logger.info({ message: "SL quantity modified at broker", sl_order_id: sl_order.id, quantity: new_quantity })
    else
      # "placed" status: brief window between broker ack and exchange confirmation.
      # Reschedule so the adjustment runs once the SL reaches trigger_pending/open.
      # Using perform_in instead of relying on a subsequent fill postback because
      # this may be the final fill (COMPLETE) with no further postback coming.
      self.class.perform_in(2.seconds, entry_order.id, placed_retry_count + 1)
      job_logger.info({ message: "SL in placed state — rescheduled adjustment", sl_order_id: sl_order.id, entry_order_id: entry_order.id, retry_count: placed_retry_count + 1 })
    end
  rescue Orders::ModifyService::ModificationError => e
    job_logger.warn({ message: "SL modification failed", sl_order_id: sl_order.id, error: e.message })
    ExceptionNotifier.notify(e)
    notify_sl_adjustment_failure(sl_order, e)
  end

  def seed_trailing_hwm(sl_order, entry_order)
    avg_price = entry_order.average_price.to_f
    key = Orders::StopLoss::Hwm::KEY.(sl_order.id)
    TradeEqt.redis.setex(key, Orders::StopLoss::Hwm::TTL, avg_price.to_s)
  rescue => e
    job_logger.error({ message: "Failed to seed trailing HWM", sl_order_id: sl_order.id, error: e.message })
  end

  def notify_sl_adjustment_failure(sl_order, error)
    return unless sl_order.user.telegram_notification_enabled?

    symbol = sl_order.instrument.symbol
    sl_order.order_notifications.create!(
      recipient: sl_order.user,
      message: "SL quantity adjustment failed for #{symbol} (#{error.message}). The SL order may have already triggered. Please verify your position."
    )
  rescue => e
    job_logger.error({ message: "Failed to create SL adjustment failure notification", sl_order_id: sl_order.id, error: e.message })
  end
end
