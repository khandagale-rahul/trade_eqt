class AddOrderConfigToStrategies < ActiveRecord::Migration[8.1]
  def change
    add_reference :strategies, :api_configuration, foreign_key: true
    add_column :strategies, :order_type, :integer
    add_column :strategies, :product_type, :integer, null: false, default: 0
    add_column :strategies, :quantity, :integer
  end
end
