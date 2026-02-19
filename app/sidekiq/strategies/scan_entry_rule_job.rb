class Strategies::ScanEntryRuleJob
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

    if Time.current.in_time_zone("Asia/Kolkata").hour >= 15
      job_logger.info({ message: "Skipping scan - after market hours", execution_id: execution_id })
      return
    end

    execution = Strategies::Execution.find(execution_id)
    strategy = execution.strategy

    job_logger.info({ message: "Loaded strategy", strategy_id: strategy.id, strategy_name: strategy.name })

    instrument_ids_to_scan = strategy.instruments_to_scan.distinct.ids
    if instrument_ids_to_scan.empty?
      job_logger.info({ message: "No instruments to scan", strategy_id: strategy.id })
      return
    end

    job_logger.info({ message: "Starting rule evaluation", instrument_count: instrument_ids_to_scan.size })

    instrument_ids = TradingEngine::Rules::Evaluation.new(
      instrument_ids: instrument_ids_to_scan,
      rules: strategy.entry_rule
    ).call

    entry_rule_execution = execution.entry_rule_executions.create(
      executed_raw_rule: strategy.entry_rule,
      execution_time_in_seconds: (Time.zone.now - start_time)
    )

    if instrument_ids.empty?
      job_logger.info({ message: "No instruments matched entry rules", strategy_id: strategy.id })
      log_job_end(start_time: start_time, matched_instruments: 0)
      return
    end

    job_logger.info({ message: "Instruments matched entry rules", matched_count: instrument_ids.size })

    rows = instrument_ids.map do |instrument_id|
      {
        rule_execution_id: entry_rule_execution.id,
        instrument_id: instrument_id,
        created_at: Time.current,
        updated_at: Time.current
      }
    end
    RuleExecutions::Instrument.insert_all(rows)

    if strategy.active_mode?
      job_logger.info({ message: "Auto-executing orders for entry signals", mode: strategy.status, instrument_count: instrument_ids.size })
      Orders::StrategyExecutionJob.perform_async(
        execution.id,
        entry_rule_execution.id,
        "entry",
        instrument_ids
      )

      # dispatch_notification(entry_rule_execution, strategy)
    end

    log_job_end(start_time: start_time, matched_instruments: instrument_ids.size)
  rescue => e
    log_job_error(e, execution_id: execution_id)
    raise
  end

  # Only execution_id determines uniqueness
  def self.lock_args_method(execution_id)
    [ execution_id ]
  end

  private

  def dispatch_notification(rule_execution, strategy)
    url = "#{Rails.application.credentials.host_url}/strategies/#{strategy.id}"

    message = "Entry Rule executed for Strategy: #{strategy.name}. Please visit #{url} to view details."

    rule_execution.rule_execution_notifications.create!(
      recipient: strategy.user,
      message: message
    )
  end
end
