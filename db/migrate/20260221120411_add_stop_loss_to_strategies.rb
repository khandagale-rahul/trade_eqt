class AddStopLossToStrategies < ActiveRecord::Migration[8.1]
  def change
    add_column :strategies, :stop_loss_enabled, :boolean, null: false, default: false
    add_column :strategies, :stop_loss_percentage, :decimal, precision: 5, scale: 2
  end
end
