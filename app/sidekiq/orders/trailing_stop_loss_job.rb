class Orders::TrailingStopLossJob
  include Sidekiq::Job
  include JobLoggable
  include Orders::StopLoss::PriceCalculator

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

    trailed = 0
    skipped = 0
    failed  = 0

    sl_orders = active_sl_orders_with_trailing
    return log_job_end(start_time: start_time, total: 0, trailed: 0, skipped: 0, failed: 0) if sl_orders.empty?

    ltp_map = fetch_ltps(sl_orders)
    hwm_map = fetch_hwms(sl_orders)

    sl_orders.each do |sl_order|
      result = trail_order(sl_order, ltp_map, hwm_map)
      case result
      when :trailed then trailed += 1
      when :skipped then skipped += 1
      end
    rescue => e
      failed += 1
      log_job_error(e, sl_order_id: sl_order.id)
      Sentry.capture_exception(e) if defined?(Sentry)
    end

    log_job_end(start_time: start_time, total: sl_orders.size, trailed: trailed, skipped: skipped, failed: failed)
  end

  private

  def active_sl_orders_with_trailing
    Order
      .where(stop_loss: true, status: %w[open trigger_pending])
      .joins(:strategy)
      .merge(Strategy.where(status: [ :live, :simulation ], trailing_sl_enabled: true, stop_loss_enabled: true))
      .includes(:strategy, :instrument, :parent_order)
  end

  def fetch_ltps(sl_orders)
    instrument_ids = sl_orders.map(&:instrument_id).uniq
    keys = instrument_ids.map { |id| "ltp:#{id}" }
    values = TradeEqt.redis.mget(*keys)
    instrument_ids.zip(values).to_h
  end

  def fetch_hwms(sl_orders)
    order_ids = sl_orders.map(&:id)
    keys = order_ids.map { |id| Orders::StopLoss::Hwm::KEY.(id) }
    values = TradeEqt.redis.mget(*keys)
    order_ids.zip(values).to_h
  end

  DEFAULT_MAX_MODIFICATIONS = Orders::Adapters::Base::MAX_MODIFICATIONS

  def trail_order(sl_order, ltp_map, hwm_map)
    strategy    = sl_order.strategy
    instrument  = sl_order.instrument

    unless strategy.simulation?
      max_modifications = adapter_max_modifications(sl_order)
      if sl_order.modify_count >= max_modifications
        notify_modification_limit_reached(sl_order, max_modifications)
        job_logger.warn({ message: "Modification limit reached, skipping trail",
                          sl_order_id: sl_order.id, modify_count: sl_order.modify_count })
        return :skipped
      end
    end
    long        = strategy.long?
    trail_pct   = strategy.trail_percentage.to_f
    tick_size   = instrument.tick_size

    ltp_str = ltp_map[sl_order.instrument_id]
    unless ltp_str
      job_logger.info({ message: "No LTP available, skipping", sl_order_id: sl_order.id })
      return :skipped
    end
    ltp = ltp_str.to_f

    # Seed watermark from entry avg_price if missing
    entry_avg = sl_order.parent_order&.average_price&.to_f
    unless entry_avg&.positive?
      job_logger.info({ message: "No entry avg_price, skipping", sl_order_id: sl_order.id })
      return :skipped
    end

    hwm_str = hwm_map[sl_order.id]
    hwm = hwm_str ? hwm_str.to_f : entry_avg

    # Update watermark — never moves against position
    new_hwm = long ? [ hwm, ltp ].max : [ hwm, ltp ].min

    # Step-based throttle: only trail if LTP moved enough from last HWM
    trail_step = strategy.trail_step_percentage.to_f
    if trail_step.positive?
      pct_change = ((new_hwm - hwm).abs / hwm) * 100
      if pct_change < trail_step
        job_logger.info({ message: "Step throttle skipped trail", sl_order_id: sl_order.id,
                          pct_change: pct_change.round(4), trail_step: trail_step })
        return :skipped
      end
    end

    # Calculate new SL trigger level
    raw_new_trigger = if long
      new_hwm * (1 - trail_pct / 100.0)
    else
      new_hwm * (1 + trail_pct / 100.0)
    end
    new_trigger = round_trigger_to_tick(raw_new_trigger, tick_size: tick_size, long: long)

    current_trigger = sl_order.trigger_price.to_f

    # Only move SL in the favorable direction
    should_trail = long ? new_trigger > current_trigger : new_trigger < current_trigger
    unless should_trail
      return :skipped
    end

    modify_params = build_modify_params(sl_order, new_trigger, tick_size: tick_size, long: long)

    if strategy.simulation?
      sl_order.update!(modify_params)
    else
      Orders::ModifyService.call(order: sl_order, params: modify_params)
    end

    # Persist HWM after the move is confirmed
    TradeEqt.redis.setex(Orders::StopLoss::Hwm::KEY.(sl_order.id),
                         Orders::StopLoss::Hwm::TTL, new_hwm.to_s)

    notify_trail(sl_order, current_trigger, new_trigger)
    job_logger.info({ message: "SL trailed", sl_order_id: sl_order.id,
                      from: current_trigger, to: new_trigger, hwm: new_hwm, ltp: ltp })
    :trailed
  rescue Orders::ModifyService::ModificationError => e
    job_logger.warn({ message: "Trail modification failed", sl_order_id: sl_order.id, error: e.message })
    Sentry.capture_exception(e) if defined?(Sentry)
    :skipped
  end

  def build_modify_params(sl_order, new_trigger, tick_size:, long:)
    case sl_order.order_type&.to_sym
    when :sl_m
      { trigger_price: new_trigger }
    when :sl
      { trigger_price: new_trigger,
        price: calculate_sl_limit_price(new_trigger, tick_size: tick_size, long: long) }
    else
      { trigger_price: new_trigger }
    end
  end

  def notify_trail(sl_order, old_trigger, new_trigger)
    return unless sl_order.user.telegram_notification_enabled?

    symbol    = sl_order.instrument.symbol
    direction = sl_order.strategy.long? ? "up" : "down"
    message   = "Trailing SL moved #{direction} for #{symbol}: #{old_trigger} → #{new_trigger}"

    sl_order.order_notifications.create!(
      recipient: sl_order.user,
      message:   message
    )
  rescue => e
    job_logger.error({ message: "Failed to send trail notification", sl_order_id: sl_order.id, error: e.message })
  end

  def adapter_max_modifications(sl_order)
    api_name = sl_order.api_configuration&.api_name
    adapter_class = case api_name
    when "zerodha" then Orders::Adapters::ZerodhaAdapter
    end
    adapter_class&.const_get(:MAX_MODIFICATIONS) || DEFAULT_MAX_MODIFICATIONS
  end

  def notify_modification_limit_reached(sl_order, max_modifications)
    limit_key = "trailing_sl:limit_notified:#{sl_order.id}"
    return if TradeEqt.redis.get(limit_key)

    TradeEqt.redis.setex(limit_key, 8.hours.to_i, "1")
    return unless sl_order.user.telegram_notification_enabled?

    symbol  = sl_order.instrument.symbol
    message = "Trailing SL for #{symbol} has reached the modification limit (#{max_modifications}) and is no longer trailing. The SL is now static."

    sl_order.order_notifications.create!(
      recipient: sl_order.user,
      message:   message
    )
  rescue => e
    job_logger.error({ message: "Failed to send modification limit notification", sl_order_id: sl_order.id, error: e.message })
  end
end
