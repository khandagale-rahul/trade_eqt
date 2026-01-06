class RuleExecution < ApplicationRecord
  belongs_to :source, polymorphic: true

  has_many :rule_executions_instruments,
            class_name: "RuleExecutions::Instrument",
            inverse_of: :rule_execution,
            dependent: :destroy
  has_many :instruments, through: :rule_executions_instruments

  before_validation :set_executed_at, on: :create

  validates :executed_at, presence: true

  private

  def set_executed_at
    self.executed_at = Time.now
  end
end
