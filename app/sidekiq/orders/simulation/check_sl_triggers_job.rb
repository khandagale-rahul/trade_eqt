# Simulation-only stop loss trigger detection.
#
# Runs every minute during market hours (09:00-15:00 IST). Checks all SL orders
# in `trigger_pending` status belonging to simulation strategies and fills them
# locally when the LTP crosses the trigger price — no broker API calls.
#
# Long positions trigger when: LTP <= trigger_price
# Short positions trigger when: LTP >= trigger_price
#
# On trigger: sets status=completed, average_price=ltp, filled_quantity=quantity.
# LTP is read in bulk from Redis (`ltp:{instrument_id}` keys written by LtpAggregator).
class Orders::Simulation::CheckSlTriggersJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :order_processing
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  on_conflict: { client: :log, server: :reject }

  # All instances of this job are the same (no arguments) — only one run at a time
  def self.lock_args_method(*) = []

  def perform
    log_job_start
    start_time = Time.zone.now

    triggered = 0
    skipped   = 0
    failed    = 0

    sl_orders = pending_simulation_sl_orders
    return log_job_end(start_time: start_time, total: 0, triggered: 0, skipped: 0, failed: 0) if sl_orders.empty?

    ltp_map = fetch_ltps(sl_orders)

    sl_orders.each do |sl_order|
      result = check_and_trigger(sl_order, ltp_map)
      case result
      when :triggered then triggered += 1
      when :skipped   then skipped += 1
      end
    rescue => e
      failed += 1
      log_job_error(e, sl_order_id: sl_order.id)
      Sentry.capture_exception(e) if defined?(Sentry)
    end

    log_job_end(start_time: start_time, total: sl_orders.size, triggered: triggered, skipped: skipped, failed: failed)
  end

  private

  def pending_simulation_sl_orders
    Order
      .where(stop_loss: true, status: "trigger_pending")
      .joins(:strategy)
      .merge(Strategy.where(status: :simulation, stop_loss_enabled: true))
      .includes(:strategy, :instrument, :user)
  end

  def fetch_ltps(sl_orders)
    instrument_ids = sl_orders.map(&:instrument_id).uniq
    keys = instrument_ids.map { |id| "ltp:#{id}" }
    values = TradeEqt.redis.mget(*keys)
    instrument_ids.zip(values).to_h
  end

  def check_and_trigger(sl_order, ltp_map)
    ltp_str = ltp_map[sl_order.instrument_id]
    if ltp_str.blank?
      job_logger.info({ message: "No LTP available, skipping", sl_order_id: sl_order.id })
      return :skipped
    end

    ltp = ltp_str.to_f
    trigger_price = sl_order.trigger_price.to_f
    long = sl_order.strategy.long?

    triggered = long ? ltp <= trigger_price : ltp >= trigger_price
    return :skipped unless triggered

    sl_order.update!(
      status: "completed",
      average_price: ltp,
      filled_quantity: sl_order.quantity,
      status_changed_at: Time.current
    )

    notify_sl_triggered(sl_order, ltp)
    job_logger.info({ message: "Simulation SL triggered", sl_order_id: sl_order.id, ltp: ltp, trigger_price: trigger_price })
    :triggered
  end

  def notify_sl_triggered(sl_order, ltp)
    return unless sl_order.user.telegram_notification_enabled?

    symbol = sl_order.instrument.symbol
    sl_order.order_notifications.create!(
      recipient: sl_order.user,
      message: "Simulation SL triggered for #{symbol} at #{ltp} (trigger: #{sl_order.trigger_price})"
    )
  rescue => e
    job_logger.error({ message: "Failed to send SL triggered notification", sl_order_id: sl_order.id, error: e.message })
  end
end
