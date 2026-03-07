class Orders::CancelParentEntryJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :order_processing
  sidekiq_options retry: 3, backtrace: true

  def perform(exit_order_id)
    exit_order = Order.find(exit_order_id)
    entry_order = exit_order.parent_order

    return unless entry_order
    return if entry_order.strategy&.simulation?
    return unless entry_order.status.in?(%w[placed open trigger_pending])
    return unless entry_order.filled_quantity < entry_order.quantity

    Orders::CancelService.call(order: entry_order)
    job_logger.info({ message: "Cancelled parent entry after exit completed",
                      entry_order_id: entry_order.id, exit_order_id: exit_order.id })
  rescue Orders::CancelService::CancellationError => e
    job_logger.warn({ message: "Failed to cancel parent entry",
                      entry_order_id: entry_order&.id, error: e.message })
    Sentry.capture_exception(e) if defined?(Sentry)
  rescue ActiveRecord::RecordNotFound
    job_logger.warn({ message: "Order not found", exit_order_id: exit_order_id })
  end
end
