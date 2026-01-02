class Screeners::RuleEvaluationService
  def initialize(instrument:, rules:)
    @instrument = instrument
    @rules = rules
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

  def evaluate_rule(instrument)
    instrument.instance_eval(@rules.squish) rescue false
  end
end
