class AddTrailingStopLossToStrategies < ActiveRecord::Migration[8.1]
  def change
    add_column :strategies, :trailing_sl_enabled, :boolean, default: false, null: false
    add_column :strategies, :trail_percentage, :decimal, precision: 5, scale: 2
  end
end
