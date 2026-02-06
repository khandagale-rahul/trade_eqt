class AddOrderConfigToStrategies < ActiveRecord::Migration[8.1]
  def change
    add_reference :strategies, :api_configuration, foreign_key: true
    add_column :strategies, :auto_execute, :boolean, default: false, null: false
    add_column :strategies, :order_type, :string, default: "MARKET"
    add_column :strategies, :product_type, :string, default: "INTRADAY"
    add_column :strategies, :quantity_mode, :string, default: "lot_size"
    add_column :strategies, :fixed_quantity, :integer
  end
end
