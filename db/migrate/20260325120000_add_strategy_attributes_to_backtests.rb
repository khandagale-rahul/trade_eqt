class AddStrategyAttributesToBacktests < ActiveRecord::Migration[8.1]
  def change
    change_table :backtests do |t|
      t.integer  :quantity_mode, null: false, default: 1
      t.integer  :quantity
      t.decimal  :max_margin_per_order, precision: 15, scale: 2
      t.integer  :daily_max_entries
      t.boolean  :trailing_sl_enabled, null: false, default: false
      t.decimal  :trail_percentage, precision: 5, scale: 2
      t.decimal  :trail_step_percentage, precision: 5, scale: 2
    end

    add_column :backtests_trades, :quantity, :integer
  end
end
