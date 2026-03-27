class AllowMultipleCompletedExitOrders < ActiveRecord::Migration[8.1]
  def up
    remove_index :orders,
                 name: "index_orders_on_execution_instrument_transaction"

    add_index :orders,
              [ :strategies_execution_id, :instrument_id, :transaction_type, :stop_loss ],
              unique: true,
              where: "strategies_execution_id IS NOT NULL AND status NOT IN ('cancelled', 'rejected')",
              name: "index_orders_on_execution_instrument_transaction"
  end

  def down
    remove_index :orders,
                 name: "index_orders_on_execution_instrument_transaction"

    add_index :orders,
              [ :strategies_execution_id, :instrument_id, :transaction_type ],
              unique: true,
              where: "strategies_execution_id IS NOT NULL AND status NOT IN ('cancelled', 'rejected')",
              name: "index_orders_on_execution_instrument_transaction"
  end
end
