class Screener < ApplicationRecord
  belongs_to :user

  has_one :rule_execution, as: :source, dependent: :destroy

  has_many :rule_executions_instruments, through: :rule_execution
  has_many :instruments, through: :rule_executions_instruments

  validate :validate_raw_rules

  private

  def validate_raw_rules
    ast = Rules::Parser.parse(raw_rules)
    Rules::Validator.call(ast)
  rescue => e
    errors.add(:base, "Defined rules are are not following Guidelines")
  end
end
