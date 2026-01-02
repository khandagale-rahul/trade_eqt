class RuleExecution < ApplicationRecord
  belongs_to :source, polymorphic: true
  has_many :rule_executions_instruments, class_name: "RuleExecutions::Instrument", dependent: :destroy
  has_many :instruments, through: :rule_executions_instruments

  validates :executed_at, presence: true
end
