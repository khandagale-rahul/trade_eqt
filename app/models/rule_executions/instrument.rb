class RuleExecutions::Instrument < ApplicationRecord
  belongs_to :rule_execution
  belongs_to :instrument
end
