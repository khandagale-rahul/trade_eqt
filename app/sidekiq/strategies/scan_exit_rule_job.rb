class Strategies::ScanExitRuleJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :strategy_execution
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 5.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform(execution_id)
    log_job_start(execution_id: execution_id)
    start_time = Time.zone.now

    execution = Strategies::Execution.find(execution_id)
    strategy = execution.strategy

    job_logger.info({ message: "Loaded strategy", strategy_id: strategy.id, strategy_name: strategy.name })

    recover_pending_sl_orders(execution) if strategy.active_mode?

    instrument_ids_to_scan = if strategy.active_mode?
                                execution.instruments_pending_exit.distinct.ids
    else
                                execution.entered_instruments.distinct.ids
    end

    if instrument_ids_to_scan.empty?
      job_logger.info({ message: "No instruments to check for exit", strategy_id: strategy.id })
      return
    end

    job_logger.info({ message: "Checking exit rules", instrument_count: instrument_ids_to_scan.size })

    entry_prices = execution.entry_orders
      .where(instrument_id: instrument_ids_to_scan)
      .where("filled_quantity > 0")
      .where.not(id: execution.exit_orders.completed.select(:parent_order_id))
      .pluck(:instrument_id, :average_price)
      .to_h

    instrument_ids = TradingEngine::Rules::Evaluation.new(
      instrument_ids: instrument_ids_to_scan,
      rules: strategy.exit_rule,
      context: { entry_prices: entry_prices },
      rule_type: :exit
    ).call

    exit_rule_execution = execution.exit_rule_executions.create(
      executed_raw_rule: strategy.exit_rule,
      execution_time_in_seconds: (Time.zone.now - start_time)
    )

    if instrument_ids.empty?
      job_logger.info({ message: "No instruments matched exit rules", strategy_id: strategy.id })
      log_job_end(start_time: start_time, exited_instruments: 0)
      return
    end

    job_logger.info({ message: "Instruments matched exit rules", exited_count: instrument_ids.size })

    rows = instrument_ids.map do |instrument_id|
      {
        rule_execution_id: exit_rule_execution.id,
        instrument_id: instrument_id,
        created_at: Time.current,
        updated_at: Time.current
      }
    end
    RuleExecutions::Instrument.insert_all(rows)

    dispatch_notification(exit_rule_execution, strategy)

    if strategy.active_mode?
      job_logger.info({ message: "Auto-executing orders for exit signals", mode: strategy.status, instrument_count: instrument_ids.size })
      Orders::ExitExecutionJob.perform_async(
        execution.id,
        exit_rule_execution.id,
        instrument_ids
      )
    end

    log_job_end(start_time: start_time, exited_instruments: instrument_ids.size)
  rescue => e
    log_job_error(e, execution_id: execution_id)
    raise
  end

  # Only execution_id determines uniqueness
  def self.lock_args_method(execution_id)
    [ execution_id ]
  end

  private

  def recover_pending_sl_orders(execution)
    # Simulation SL orders are created with trigger_pending (never pending),
    # so recovery only applies to live strategies.
    return if execution.strategy.simulation?

    pending_sl_orders = execution.exit_orders.where(stop_loss: true, status: "pending", broker_order_id: nil)
    return if pending_sl_orders.none?

    job_logger.info({ message: "Recovering pending SL orders", count: pending_sl_orders.count, execution_id: execution.id })

    pending_sl_orders.each do |sl_order|
      ::Orders::PlaceService.call(order: sl_order)
      job_logger.info({ message: "SL order recovered and placed", sl_order_id: sl_order.id })
    rescue ::Orders::PlaceService::PlacementError => e
      job_logger.error({ message: "SL order recovery failed — broker rejected again", sl_order_id: sl_order.id, error: e.message })
      ExceptionNotifier.notify(e)
    end
  end

  def dispatch_notification(rule_execution, strategy)
    url = "#{Rails.application.credentials.host_url}/strategies/#{strategy.id}"

    message = "Exit Rule executed for Strategy: #{strategy.name}. Please visit #{url} to view details."

    rule_execution.rule_execution_notifications.create!(
      recipient: strategy.user,
      message: message
    )
  end
end
