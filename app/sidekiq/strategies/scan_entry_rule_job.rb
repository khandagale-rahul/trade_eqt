class Strategies::ScanEntryRuleJob
  include Sidekiq::Job

  def perform(execution_id)
    execution = Strategies::Execution.find_by(id: execution_id)
    strategy = execution.strategy

    instruments = strategy.instruments_to_scan
    return if instruments.empty?

    instrument_ids = RuleEvaluationService.new(
      instruments: instruments,
      rules: strategy.entry_rule
    ).call

    entry_rule_execution = execution.entry_rule_executions.create(executed_at: Time.current, executed_raw_rule: strategy.entry_rule)
    return if instrument_ids.empty?

    rows = instrument_ids.map do |instrument_id|
      {
        rule_execution_id: entry_rule_execution.id,
        instrument_id: instrument_id,
        created_at: Time.current,
        updated_at: Time.current
      }
    end
    RuleExecutions::Instrument.insert_all(rows)
  end
end
