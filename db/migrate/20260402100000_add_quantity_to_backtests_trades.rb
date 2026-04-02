class AddQuantityToBacktestsTrades < ActiveRecord::Migration[8.1]
  def change
    add_column :backtests_trades, :quantity, :integer, null: false, default: 0
  end
end
