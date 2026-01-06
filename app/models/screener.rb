class Screener < ApplicationRecord
  belongs_to :user

  has_one :rule_execution, as: :source, dependent: :destroy

  has_many :rule_executions_instruments, through: :rule_execution
  has_many :instruments, through: :rule_executions_instruments
end
