class Orders::StrategyExecutionJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :order_processing
  sidekiq_options backtrace: true

  def perform(execution_id, rule_execution_id, signal_type, instrument_ids)
    log_job_start(execution_id: execution_id, signal_type: signal_type, instrument_count: instrument_ids.size)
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
        return
      end
    end

    transaction_type = signal_type == "entry" ? strategy.entry_transaction_type : strategy.exit_transaction_type

    orders = if signal_type == "entry"
      create_entry_orders(execution, strategy, rule_execution_id, instrument_ids, transaction_type, signal_type)
    else
      create_signal_orders(execution, strategy, rule_execution_id, instrument_ids, transaction_type, signal_type)
    end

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
      instrument_ids = orders.map(&:instrument_id)

      if instrument_ids.any?
        redis_ltps = TradeEqt.redis.mget(*instrument_ids.map { |id| "ltp:#{id}" })
        ltp_map = instrument_ids.zip(redis_ltps).each_with_object({}) do |(id, val), map|
          map[id] = val&.to_f
        end

        missing_ids = ltp_map.filter_map { |id, ltp| id if ltp.nil? }
        ltp_map.merge!(fetch_ltps_via_api(missing_ids, api_config)) if missing_ids.any?

        orders.each do |order|
          order.update!(
            status: "completed",
            average_price: ltp_map[order.instrument_id],
            filled_quantity: order.quantity,
            status_changed_at: Time.current
          )
        end
      end
    end

    log_job_end(start_time: start_time, orders_created: orders.size, orders_placed: orders_placed, orders_failed: orders_failed)
  rescue => e
    log_job_error(e, execution_id: execution_id)
    raise
  end

  private

  def create_entry_orders(execution, strategy, rule_execution_id, instrument_ids, transaction_type, signal_type)
    orders = []

    execution.with_lock do
      today_entry_count = execution.orders.where(transaction_type: transaction_type).count
      remaining_slots = strategy.daily_max_entry - today_entry_count

      if remaining_slots <= 0
        job_logger.info({ message: "Daily max entry limit reached", strategy_id: strategy.id, limit: strategy.daily_max_entry })
        return orders
      end

      instruments = load_instruments(instrument_ids.first(remaining_slots))

      instruments.each do |instrument|
        order = create_single_order(execution, strategy, rule_execution_id, instrument, transaction_type, signal_type)
        orders << order if order
      end
    end

    orders
  end

  def create_signal_orders(execution, strategy, rule_execution_id, instrument_ids, transaction_type, signal_type)
    instruments = load_instruments(instrument_ids)

    instruments.filter_map do |instrument|
      create_single_order(execution, strategy, rule_execution_id, instrument, transaction_type, signal_type)
    end
  end

  def create_single_order(execution, strategy, rule_execution_id, instrument, transaction_type, signal_type)
    rule_exec_instrument = RuleExecutions::Instrument.find_by(
      rule_execution_id: rule_execution_id,
      instrument_id: instrument.id
    )

    exchange_record = instrument.instruments_exchanges.detect(&:nse?) || instrument.instruments_exchanges.first
    exchange = exchange_record&.exchange || "nse"

    order_attrs = {
      user: strategy.user,
      instrument: instrument,
      api_configuration: strategy.api_configuration,
      strategy: strategy,
      strategies_execution: execution,
      transaction_type: transaction_type
    }

    # Use find_or_create_by to handle race conditions
    # The unique index ensures only one order per execution/instrument/transaction_type
    order = Order.find_or_create_by(order_attrs) do |new_order|
      new_order.rule_executions_instrument = rule_exec_instrument
      new_order.order_type = strategy.order_type || :market
      new_order.product_type = strategy.product_type || :intraday
      new_order.quantity = strategy.quantity
      new_order.exchange = exchange
      new_order.validity = "day"
      new_order.tag = "ST#{strategy.id}"[0, 20]

      if signal_type == "exit"
        entry_order = Order.find_by(
          strategies_execution_id: execution.id,
          instrument_id: instrument.id,
          transaction_type: strategy.entry_transaction_type
        )
        new_order.parent_order = entry_order
      end
    end

    if order.previously_new_record?
      order
    else
      job_logger.info({ message: "Order already exists", order_id: order.id, instrument_id: instrument.id, transaction_type: transaction_type })
      nil
    end
  rescue ActiveRecord::RecordNotUnique
    # Another process created the order between our find and create
    job_logger.info({ message: "Duplicate order prevented by DB constraint", instrument_id: instrument.id, transaction_type: transaction_type })
    nil
  rescue => e
    job_logger.error({ message: "Order creation failed", instrument_id: instrument.id, error: e.message })
    Sentry.capture_exception(e) if defined?(Sentry)
    nil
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

  def fetch_ltps_via_api(instrument_ids, api_config)
    return {} if api_config.nil? || api_config.requires_reauthorization?

    instruments = Instrument.where(id: instrument_ids).includes(:instruments_exchanges)
    key_to_id = instruments.each_with_object({}) do |instrument, map|
      exchange_record = instrument.instruments_exchanges.detect(&:nse?) || instrument.instruments_exchanges.first
      exchange = exchange_record&.exchange&.upcase || "NSE"
      map["#{exchange}:#{instrument.symbol}"] = instrument.id
    end

    return {} if key_to_id.empty?

    api_service_class = Brokers::Registry.fetch(api_config.api_name, type: :api_service)
    api = api_service_class.new(api_key: api_config.api_key, access_token: api_config.access_token)
    api.quote_ltp(i: key_to_id.keys.join("&i="))
    return {} unless api.response[:status] == "success"

    key_to_id.each_with_object({}) do |(key, id), result|
      ltp = api.response.dig(:data, key, :last_price)&.to_f
      result[id] = ltp if ltp
    end
  rescue => e
    job_logger.error({ message: "LTP bulk API fallback failed", instrument_ids: instrument_ids, error: e.message })
    {}
  end

  def load_instruments(instrument_ids)
    Instrument.where(id: instrument_ids).includes(:instruments_exchanges)
  end
end
