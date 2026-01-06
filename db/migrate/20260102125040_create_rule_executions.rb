class CreateRuleExecutions < ActiveRecord::Migration[8.1]
  def change
    create_table :rule_executions do |t|
      t.references :source, polymorphic: true, null: false
      t.datetime :executed_at, null: false
      t.text :executed_raw_rule, null: false
      t.string :system_tag

      t.timestamps
    end
  end
end
