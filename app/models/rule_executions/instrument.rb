class RuleExecutions::Instrument < ApplicationRecord
  belongs_to :rule_execution, inverse_of: :rule_executions_instruments
  belongs_to :instrument

  has_one :order, dependent: :nullify
end
