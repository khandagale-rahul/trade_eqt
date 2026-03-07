class Orders::CancelOrphanedSlJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :order_processing
  sidekiq_options retry: 3, backtrace: true

  def perform(entry_order_id)
    entry_order = Order.find(entry_order_id)

    return unless entry_order.cancelled?
    return unless entry_order.filled_quantity.positive?
    return unless entry_order.strategy&.stop_loss_active?

    execution = entry_order.strategies_execution
    active_sl_orders = execution.exit_orders
      .includes(:instrument, :user)
      .where(instrument_id: entry_order.instrument_id, stop_loss: true)
      .where(status: %w[pending placed open trigger_pending])

    active_sl_orders.each do |sl_order|
      cancel_sl_order(sl_order, entry_order)
    end
  rescue ActiveRecord::RecordNotFound
    job_logger.warn({ message: "Entry order not found", entry_order_id: entry_order_id })
  end

  private

  def cancel_sl_order(sl_order, entry_order)
    symbol = sl_order.instrument.symbol

    if sl_order.pending? || sl_order.strategy&.simulation?
      sl_order.update!(status: "cancelled", status_changed_at: Time.current)
    else
      Orders::CancelService.call(order: sl_order)
    end

    notify_sl(sl_order, symbol, "SL order auto-cancelled for #{symbol}. Reason: Entry order was cancelled (filled #{entry_order.filled_quantity}/#{entry_order.quantity})")
    job_logger.info({ message: "Cancelled orphaned SL order", sl_order_id: sl_order.id,
                      entry_order_id: entry_order.id, symbol: symbol })
  rescue Orders::CancelService::CancellationError => e
    job_logger.warn({ message: "Failed to cancel orphaned SL order", sl_order_id: sl_order.id, error: e.message })
    Sentry.capture_exception(e) if defined?(Sentry)
    notify_sl(sl_order, symbol, "Failed to cancel SL order for #{symbol} after entry cancellation. Please cancel manually.")
  end

  def notify_sl(sl_order, symbol, message)
    return unless sl_order.user.telegram_notification_enabled?

    sl_order.order_notifications.create!(
      recipient: sl_order.user,
      message: message
    )
  rescue => e
    job_logger.error({ message: "Failed to create SL notification", sl_order_id: sl_order.id, symbol: symbol, error: e.message })
  end
end
