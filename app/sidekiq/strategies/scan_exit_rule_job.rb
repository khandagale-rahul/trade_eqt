class Strategies::ScanExitRuleJob
  include Sidekiq::Job

  def perform(execution_id)
    execution = Strategies::Execution.find_by(id: execution_id)
    strategy = execution.strategy

    entered_instruments = execution.entered_instruments
    return if entered_instruments.empty?

    instrument_ids = RuleEvaluationService.new(
      instruments: entered_instruments,
      rules: strategy.exit_rule
    ).call

    exit_rule_execution = execution.exit_rule_executions.create(executed_at: Time.current, executed_raw_rule: strategy.exit_rule)
    return if instrument_ids.empty?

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
end
