class Screener < ApplicationRecord
  include PublicIdentifiable

  belongs_to :user

  has_one :rule_execution, as: :source, dependent: :destroy

  has_many :rule_executions_instruments, through: :rule_execution
  has_many :instruments, through: :rule_executions_instruments

  validates :name, :raw_rules, presence: true
  validate :validate_raw_rules

  private

  def validate_raw_rules
    ast = TradingEngine::Rules::Parser.parse(raw_rules)
    TradingEngine::Rules::Validator.call(ast)
  rescue => e
    message = e.message || "Defined rules are are not following Guidelines"
    errors.add(:base, message)
  end
end
