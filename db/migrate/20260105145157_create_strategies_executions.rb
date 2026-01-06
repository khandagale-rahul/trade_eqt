class CreateStrategiesExecutions < ActiveRecord::Migration[8.1]
  def change
    create_table :strategies_executions do |t|
      t.references :strategy, null: false, foreign_key: true
      t.integer :status
      t.datetime :initiated_at
      t.datetime :completed_at
      t.integer :pre_rule_execution_count
      t.integer :entry_rule_execution_count
      t.integer :exit_rule_execution_count

      t.timestamps
    end

    add_index :strategies_executions, :status
  end
end
