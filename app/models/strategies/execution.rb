class Strategies::Execution < ApplicationRecord
  belongs_to :strategy

  has_many :entry_rule_executions, -> { where(system_tag: "entry_rule") },
           class_name: "RuleExecution",
           as: :source,
           dependent: :destroy
  has_many :entered_instruments, through: :entry_rule_executions, source: :instruments

  has_many :exit_rule_executions, -> { where(system_tag: "exit_rule") },
           class_name: "RuleExecution",
           as: :source,
           dependent: :destroy
  has_many :exited_instruments, through: :exit_rule_executions, source: :instruments

  has_many :orders, foreign_key: :strategies_execution_id, dependent: :nullify
  has_many :entry_orders, -> { where(parent_order_id: nil) },
           class_name: "Order", foreign_key: :strategies_execution_id
  has_many :exit_orders, -> { where.not(parent_order_id: nil) },
           class_name: "Order", foreign_key: :strategies_execution_id

  def instruments_pending_exit
    active_rule_exit_ids = exit_orders
      .where(stop_loss: false)
      .where(status: %w[pending placed open trigger_pending])
      .select(:instrument_id)

    completed_exit_ids = exit_orders
      .where(status: "completed")
      .select(:instrument_id)

    Instrument.where(
      id: entry_orders.where("status = 'completed' OR (status = 'cancelled' AND filled_quantity > 0)").select(:instrument_id)
    ).where.not(id: active_rule_exit_ids)
     .where.not(id: completed_exit_ids)
  end
end
