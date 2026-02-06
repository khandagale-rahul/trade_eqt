class Orders::StrategyExecutionJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :default
  sidekiq_options backtrace: true

  def perform(execution_id, rule_execution_id, signal_type, instrument_ids)
    log_job_start(execution_id: execution_id, signal_type: signal_type, instrument_count: instrument_ids.size)
    start_time = Time.now

    execution = Strategies::Execution.find(execution_id)
    strategy = execution.strategy
    api_config = strategy.api_configuration

    unless api_config&.oauth_authorized?
      job_logger.warn({ message: "No active API configuration", strategy_id: strategy.id })
      return
    end

    if api_config.token_expired?
      job_logger.warn({ message: "API token expired", strategy_id: strategy.id })
      return
    end

    instruments_to_process = instrument_ids
    if signal_type == "entry"
      today_entry_count = execution.orders.transaction_type_buy.today.count
      remaining_slots = strategy.daily_max_entry - today_entry_count
      if remaining_slots <= 0
        job_logger.info({ message: "Daily max entry limit reached", strategy_id: strategy.id, limit: strategy.daily_max_entry })
        return
      end
      instruments_to_process = instrument_ids.first(remaining_slots)
    end

    orders_created = 0
    orders_failed = 0

    instruments_to_process.each do |instrument_id|
      success = create_and_place_order(
        execution: execution,
        rule_execution_id: rule_execution_id,
        instrument_id: instrument_id,
        signal_type: signal_type,
        api_config: api_config,
        strategy: strategy
      )
      if success
        orders_created += 1
      else
        orders_failed += 1
      end
    end

    log_job_end(start_time: start_time, orders_created: orders_created, orders_failed: orders_failed)
  rescue => e
    log_job_error(e, execution_id: execution_id)
    raise
  end

  private

  def create_and_place_order(execution:, rule_execution_id:, instrument_id:, signal_type:, api_config:, strategy:)
    instrument = Instrument.find(instrument_id)
    rule_exec_instrument = RuleExecutions::Instrument.find_by(
      rule_execution_id: rule_execution_id,
      instrument_id: instrument_id
    )

    order = Order.create!(
      user: strategy.user,
      instrument: instrument,
      api_configuration: api_config,
      strategy: strategy,
      strategies_execution: execution,
      rule_executions_instrument: rule_exec_instrument,
      transaction_type: signal_type == "entry" ? "buy" : "sell",
      order_type: (strategy.order_type || "market").downcase,
      product_type: (strategy.product_type || "intraday").downcase,
      quantity: calculate_quantity(instrument, strategy),
      exchange: "nse",
      validity: "day",
      tag: "ST#{strategy.id}"[0, 20]
    )

    ::Orders::PlaceService.call(order: order)
    true
  rescue ::Orders::PlaceService::PlacementError => e
    job_logger.error({ message: "Order placement failed", instrument_id: instrument_id, error: e.message })
    false
  rescue => e
    job_logger.error({ message: "Order creation failed", instrument_id: instrument_id, error: e.message })
    false
  end

  def calculate_quantity(instrument, strategy)
    if strategy.fixed_quantity_mode?
      strategy.fixed_quantity
    else
      instrument.instruments_exchanges.find_by(exchange: :nse)&.lot_size || 1
    end
  end
end
