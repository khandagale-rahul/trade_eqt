class AddModifyCountToOrders < ActiveRecord::Migration[8.1]
  def change
    add_column :orders, :modify_count, :integer, default: 0, null: false
  end
end
