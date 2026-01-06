class Strategies::Executions::PreRuleService
  def initialize(instrument:, pre_rule:)
    @instrument = instrument
    @pre_rule = pre_rule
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
    instrument.instance_eval(@pre_rule.squish) rescue false
  end
end
