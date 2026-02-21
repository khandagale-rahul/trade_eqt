class Orders::CreateStopLossJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :order_processing
  sidekiq_options retry: false, backtrace: true

  def perform(order_id)
    log_job_start(order_id: order_id)
    start_time = Time.zone.now

    order = Order.find(order_id)

    unless eligible?(order)
      job_logger.info({ message: "Skipping SL creation — not eligible", order_id: order_id })
      return
    end

    if active_exit_order_exists?(order)
      job_logger.info({ message: "Skipping SL creation — exit order already exists", order_id: order_id })
      return
    end

    sl_order = ::Orders::StopLossOrderCreator.call(entry_order: order)

    if sl_order
      begin
        ::Orders::PlaceService.call(order: sl_order)
        log_job_end(start_time: start_time, order_id: order_id, sl_order_id: sl_order.id)
      rescue ::Orders::PlaceService::PlacementError => e
        # Broker rejected the order — it is NOT on the exchange. The pending SL order
        # remains in the DB and will be retried by ScanExitRuleJob on its next run.
        # Do not re-raise: this is an external (broker) failure, not an internal error.
        job_logger.error({ message: "SL order placement failed — broker rejected; ScanExitRuleJob will retry", order_id: order_id, sl_order_id: sl_order.id, error: e.message })
        Sentry.capture_exception(e) if defined?(Sentry)
        log_job_end(start_time: start_time, order_id: order_id, sl_order_placed: false)
      end
    else
      job_logger.info({ message: "SL order already existed (idempotent)", order_id: order_id })
      log_job_end(start_time: start_time, order_id: order_id)
    end
  rescue ActiveRecord::RecordNotFound
    job_logger.warn({ message: "Order not found", order_id: order_id })
  rescue => e
    log_job_error(e, order_id: order_id)
    raise
  end

  private

  def eligible?(order)
    order.entry_order? &&
      order.completed? &&
      order.strategy&.live? &&
      order.strategy&.stop_loss_enabled?
  end

  def active_exit_order_exists?(order)
    return false unless order.strategies_execution

    order.strategies_execution.exit_orders
      .where(instrument_id: order.instrument_id)
      .where.not(status: %w[rejected cancelled])
      .exists?
  end
end
