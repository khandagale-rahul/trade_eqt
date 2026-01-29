class RuleExecution < ApplicationRecord
  belongs_to :source, polymorphic: true

  has_many :rule_executions_instruments,
            class_name: "RuleExecutions::Instrument",
            inverse_of: :rule_execution,
            dependent: :delete_all
  has_many :instruments, through: :rule_executions_instruments
  has_many :rule_execution_notifications, as: :notifiable, dependent: :destroy

end
