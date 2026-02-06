class Strategy < ApplicationRecord
  include AASM

  belongs_to :user
  belongs_to :screener, optional: true
  belongs_to :api_configuration, optional: true

  has_one :pre_rule_execution, -> { where(system_tag: "pre_rule", executed_raw_rule: "na") },
          class_name: "RuleExecution",
          as: :source,
          dependent: :destroy

  has_one :todays_execution, -> { where("DATE(initiated_at) = ?", Date.current) },
          class_name: "Strategies::Execution"

  has_many :executions, class_name: "Strategies::Execution", dependent: :destroy
  has_many :orders, dependent: :nullify

  accepts_nested_attributes_for :pre_rule_execution

  aasm column: :status do
    state :draft, initial: true
    state :deployed, :inactive

    event :deactivate do
      transitions from: [ :deployed ], to: :inactive
    end

    event :deploy do
      transitions from: [ :draft, :inactive ], to: :deployed
    end
  end

  validates :screener_id,
            :run_screener_at,
            presence: true,
            if: :is_screener_based?
  validates :pre_rule_execution,
            presence: true,
            if: :is_custom?
  validates :api_configuration,
            presence: true,
            if: :auto_execute?
  validates :fixed_quantity,
            presence: true,
            numericality: { greater_than: 0, only_integer: true },
            if: :fixed_quantity_mode?

  validate :validate_entry_rule,
           :validate_exit_rule
  validate :validate_api_configuration_belongs_to_user

  before_save :clear_redundant_pre_scan_data

  def is_custom?
    pre_scan_type == "custom"
  end

  def is_screener_based?
    pre_scan_type == "screener_based"
  end

  def auto_execute?
    auto_execute == true
  end

  def fixed_quantity_mode?
    quantity_mode == "fixed"
  end

  def instruments_to_scan
    base = if is_custom?
      pre_rule_execution.instruments
    elsif is_screener_based?
      screener.instruments
    else
      Instrument.none
    end
    base.merge(Instrument.available_for_trading)
  end

  private

  def validate_entry_rule
    return unless changes.include?(:entry_rule)

    validate_rule(entry_rule)
  rescue
    errors.add(:entry_rule, "is not following Guidelines")
  end

  def validate_exit_rule
    return unless changes.include?(:exit_rule)

    validate_rule(exit_rule)
  rescue
    errors.add(:exit_rule, "is not following Guidelines")
  end

  def validate_rule(raw_rules)
    ast = Rules::Parser.parse(raw_rules)
    Rules::Validator.call(ast)
  end

  def clear_redundant_pre_scan_data
    if is_custom?
      self.screener_id = nil
      self.run_screener_at = nil
    elsif is_screener_based?
      self.pre_rule_execution = nil
    end
  end

  def validate_api_configuration_belongs_to_user
    return unless api_configuration.present?
    return if api_configuration.user_id == user_id

    errors.add(:api_configuration, "must belong to the same user")
  end
end
