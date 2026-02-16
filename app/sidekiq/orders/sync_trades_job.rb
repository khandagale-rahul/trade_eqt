class Orders::SyncTradesJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :order_processing
  sidekiq_options backtrace: true, retry: 3

  def perform(order_id)
    log_job_start(order_id: order_id)
    start_time = Time.zone.now

    order = Order.find(order_id)

    result = ::Orders::SyncTradesService.call(order: order)

    log_job_end(
      start_time: start_time,
      order_id: order_id,
      status: result[:status],
      trades_synced: result[:trades_synced] || 0
    )
  rescue ActiveRecord::RecordNotFound
    job_logger.warn({ message: "Order not found", order_id: order_id })
  rescue => e
    log_job_error(e, order_id: order_id)
    raise
  end
end
