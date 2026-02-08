class AddUniqueIndexToOrders < ActiveRecord::Migration[8.1]
  def change
    add_index :orders,
              [ :strategies_execution_id, :instrument_id, :transaction_type ],
              unique: true,
              name: "index_orders_on_execution_instrument_transaction",
              where: "strategies_execution_id IS NOT NULL"
  end
end
