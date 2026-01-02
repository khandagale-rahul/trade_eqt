class CreateRuleExecutionsInstruments < ActiveRecord::Migration[8.1]
  def change
    create_table :rule_executions_instruments do |t|
      t.references :rule_execution, null: false, foreign_key: true
      t.references :instrument, null: false, foreign_key: true

      t.timestamps
    end
  end
end
