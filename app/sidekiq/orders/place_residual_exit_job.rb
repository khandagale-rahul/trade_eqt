class Orders::PlaceResidualExitJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :order_processing
  sidekiq_options retry: 3, backtrace: true

  def perform(sl_order_id)
    log_job_start(sl_order_id: sl_order_id)
    start_time = Time.zone.now

    sl_order = Order.find(sl_order_id)
    entry_order = sl_order.parent_order

    unless eligible?(sl_order, entry_order)
      job_logger.info({ message: "Skipping — not eligible", sl_order_id: sl_order_id })
      return
    end

    residual_qty = entry_order.filled_quantity - sl_order.filled_quantity
    if residual_qty <= 0
      job_logger.info({ message: "No residual qty — SL covered full entry", sl_order_id: sl_order_id })
      return
    end

    residual_order = find_or_create_residual_order(sl_order, entry_order, residual_qty)
    unless residual_order&.pending?
      job_logger.info({ message: "Residual order already active or placement already handled", sl_order_id: sl_order_id })
      return
    end

    Orders::PlaceService.call(order: residual_order)
    log_job_end(start_time: start_time, residual_order_id: residual_order.id, qty: residual_qty)
    notify_residual_placed(residual_order, sl_order, entry_order)
  rescue ActiveRecord::RecordNotFound
    job_logger.warn({ message: "SL order not found", sl_order_id: sl_order_id })
  rescue Orders::PlaceService::PlacementError => e
    job_logger.error({ message: "Residual exit placement failed", sl_order_id: sl_order_id, error: e.message })
    ExceptionNotifier.notify(e)
    notify_placement_failure(sl_order_id, e)
  rescue => e
    log_job_error(e, sl_order_id: sl_order_id)
    raise
  end

  private

  def eligible?(sl_order, entry_order)
    sl_order.completed? &&
      entry_order.present? &&
      sl_order.strategy&.live?
  end

  def find_or_create_residual_order(sl_order, entry_order, residual_qty)
    Order.not_failed.find_or_create_by(
      strategies_execution: entry_order.strategies_execution,
      instrument:           entry_order.instrument,
      transaction_type:     sl_order.transaction_type,
      stop_loss:            false
    ) do |new_order|
      new_order.user              = entry_order.user
      new_order.api_configuration = entry_order.api_configuration
      new_order.strategy          = entry_order.strategy
      new_order.parent_order      = entry_order
      new_order.order_type        = "market"
      new_order.product_type      = entry_order.product_type
      new_order.quantity          = residual_qty
      new_order.exchange          = entry_order.exchange
      new_order.validity          = "day"
    end
  rescue ActiveRecord::RecordNotUnique
    nil
  end

  def notify_residual_placed(residual_order, sl_order, entry_order)
    return unless residual_order.user.telegram_notification_enabled?

    symbol = residual_order.instrument.symbol
    residual_order.order_notifications.create!(
      recipient: residual_order.user,
      message: "Residual exit placed: #{residual_order.transaction_type.upcase} #{residual_order.quantity} #{symbol} at MARKET (SL triggered for #{sl_order.filled_quantity}/#{entry_order.filled_quantity} qty)"
    )
  rescue => e
    job_logger.error({ message: "Failed to send residual exit notification", error: e.message })
  end

  def notify_placement_failure(sl_order_id, error)
    sl_order = Order.find_by(id: sl_order_id)
    return unless sl_order&.user&.telegram_notification_enabled?

    symbol = sl_order.instrument.symbol
    sl_order.order_notifications.create!(
      recipient: sl_order.user,
      message: "Residual exit for #{symbol} failed to place (#{error.message}). Please exit remaining position manually."
    )
  rescue => e
    job_logger.error({ message: "Failed to send residual placement failure notification", error: e.message })
  end
end
