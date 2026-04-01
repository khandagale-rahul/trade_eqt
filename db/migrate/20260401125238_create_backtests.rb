class CreateBacktests < ActiveRecord::Migration[8.1]
  def change
    create_table :backtests do |t|
      t.references :user, null: false, foreign_key: true
      t.string :name, null: false
      t.text :entry_rule, null: false
      t.text :exit_rule, null: false
      t.integer :position_type, null: false, default: 1
      t.boolean :stop_loss_enabled, default: false
      t.decimal :stop_loss_percentage, precision: 5, scale: 2
      t.date :start_date, null: false
      t.date :end_date, null: false
      t.integer :status, null: false, default: 0
      t.text :error_message
      t.jsonb :summary_stats, default: {}
      t.datetime :started_at
      t.datetime :completed_at
      t.integer  :quantity_mode, null: false, default: 2
      t.integer  :quantity
      t.decimal  :max_margin_per_order, precision: 15, scale: 2
      t.integer  :daily_max_entries
      t.boolean  :trailing_sl_enabled, null: false, default: false
      t.decimal  :trail_percentage, precision: 5, scale: 2
      t.decimal  :trail_step_percentage, precision: 5, scale: 2
      t.timestamps
    end

    create_table :backtests_instruments do |t|
      t.references :backtest, null: false, foreign_key: true
      t.references :instrument, null: false, foreign_key: true
      t.timestamps
    end
    add_index :backtests_instruments, [ :backtest_id, :instrument_id ], unique: true

    create_table :backtests_trades do |t|
      t.references :backtest, null: false, foreign_key: true
      t.references :instrument, null: false, foreign_key: true
      t.integer :position_type, null: false
      t.decimal :entry_price, precision: 15, scale: 6, null: false
      t.datetime :entry_timestamp, null: false
      t.decimal :exit_price, precision: 15, scale: 6
      t.datetime :exit_timestamp
      t.integer :exit_reason
      t.decimal :stop_loss_trigger_price, precision: 15, scale: 6
      t.decimal :pnl, precision: 15, scale: 6
      t.decimal :pnl_percentage, precision: 10, scale: 4
      t.timestamps
    end
    add_index :backtests_trades, [ :backtest_id, :instrument_id ]
  end
end
