class CreateOrders < ActiveRecord::Migration[8.1]
  def change
    create_table :orders do |t|
      # Associations
      t.references :user, null: false, foreign_key: true
      t.references :instrument, null: false, foreign_key: true
      t.references :api_configuration, null: false, foreign_key: true
      t.references :strategy, foreign_key: true
      t.references :strategies_execution, foreign_key: true
      t.references :rule_executions_instrument, foreign_key: { to_table: :rule_executions_instruments }
      t.references :parent_order, foreign_key: { to_table: :orders }

      # Core order fields (broker-agnostic)
      t.integer :transaction_type, null: false
      t.integer :order_type, null: false
      t.integer :product_type, null: false
      t.integer :quantity, null: false
      t.decimal :price, precision: 15, scale: 2
      t.decimal :trigger_price, precision: 15, scale: 2
      t.integer :validity, null: false
      t.integer :disclosed_quantity, default: 0
      t.string :tag, limit: 20

      # Status tracking
      t.string :status, null: false, default: "pending"
      t.string :status_message
      t.datetime :status_changed_at

      # Broker response
      t.string :broker_order_id
      t.string :exchange_order_id
      t.integer :exchange, null: false

      # Execution details (updated via postback)
      t.integer :filled_quantity, default: 0
      t.integer :pending_quantity
      t.integer :cancelled_quantity, default: 0
      t.decimal :average_price, precision: 15, scale: 2

      # Flexible JSON fields
      t.jsonb :broker_params, default: {}
      t.jsonb :broker_response, default: {}
      t.jsonb :metadata, default: {}

      # Timestamps
      t.datetime :placed_at
      t.datetime :exchange_timestamp
      t.datetime :last_updated_at

      t.timestamps
    end

    add_index :orders, :status
    add_index :orders, :broker_order_id
    add_index :orders, [ :user_id, :status ]
    add_index :orders, [ :strategy_id, :status ]
  end
end
