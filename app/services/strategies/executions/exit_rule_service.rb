class Strategies::Executions::ExitRuleService
  def initialize(instrument:, exit_rule:)
    @instrument = instrument
    @exit_rule = exit_rule
  end

  def call
    result = false

    ActiveRecord::Base.transaction(requires_new: true) do
      result = evaluate_rule(@instrument)
      raise ActiveRecord::Rollback
    end

    # to ensure only true is returned from rules and not other truthy values
    result.is_a?(TrueClass)
  end

  private

  def evaluate_rule(instrument)
    instrument.instance_eval(@exit_rule.squish) rescue false
  end
end
