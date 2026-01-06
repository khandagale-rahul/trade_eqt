class CreateStrategies < ActiveRecord::Migration[8.1]
  def change
    create_table :strategies do |t|
      t.references :user, null: false, foreign_key: true
      t.string :name
      t.string :status, null: false
      t.text :entry_rule
      t.text :exit_rule
      t.integer :daily_max_entry, default: 5, null: false
      t.text :description
      t.string :pre_scan_type
      t.references :screener, foreign_key: true
      t.time :run_screener_at

      t.timestamps
    end
  end
end
