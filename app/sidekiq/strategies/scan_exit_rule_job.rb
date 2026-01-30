class Strategies::ScanExitRuleJob
  include Sidekiq::Job

  queue_as :default
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 1.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform(execution_id)
    execution = Strategies::Execution.find_by(id: execution_id)
    strategy = execution.strategy

    entered_instruments = execution.entered_instruments
    return if entered_instruments.empty?
    start_time = Time.now

    instrument_ids = RuleEvaluationService.new(
      instruments: entered_instruments.distinct,
      rules: strategy.exit_rule
    ).call

    exit_rule_execution = execution.exit_rule_executions.create(
      executed_raw_rule: strategy.exit_rule,
      execution_time_in_seconds: (Time.now - start_time)
    )
    return if instrument_ids.empty?

    dispatch_notification(exit_rule_execution, strategy)

    rows = instrument_ids.map do |instrument_id|
      {
        rule_execution_id: exit_rule_execution.id,
        instrument_id: instrument_id,
        created_at: Time.current,
        updated_at: Time.current
      }
    end
    RuleExecutions::Instrument.insert_all(rows)
  end

  # Only execution_id determines uniqueness
  def self.lock_args_method(execution_id)
    [ execution_id ]
  end

  private

  def dispatch_notification(rule_execution, strategy)
    url = "#{Rails.application.credentials.host_url}/strategies/#{strategy.id}"

    message = "Exit Rule executed for Strategy: #{strategy.name}. Please visit #{url} to view details."

    rule_execution.rule_execution_notifications.create!(
      recipient: strategy.user,
      message: message
    )
  end
end
