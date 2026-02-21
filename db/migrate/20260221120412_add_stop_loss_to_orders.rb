class AddStopLossToOrders < ActiveRecord::Migration[8.1]
  def change
    add_column :orders, :stop_loss, :boolean, null: false, default: false
    add_index  :orders, :stop_loss, where: "stop_loss = true", name: "index_orders_stop_loss_true"
  end
end
