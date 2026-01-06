class Strategies::Execution < ApplicationRecord
  belongs_to :strategy

  has_many :pre_rule_execution, -> { where(system_tag: "pre_rule") },
          class_name: "RuleExecution",
          as: :source,
          dependent: :destroy
  has_many :entry_rule_execution, -> { where(system_tag: "entry_rule") },
          class_name: "RuleExecution",
          as: :source,
          dependent: :destroy
  has_many :exit_rule_execution, -> { where(system_tag: "exit_rule") },
          class_name: "RuleExecution",
          as: :source,
          dependent: :destroy
end
