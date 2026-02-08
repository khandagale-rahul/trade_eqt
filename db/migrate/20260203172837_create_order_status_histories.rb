class CreateOrderStatusHistories < ActiveRecord::Migration[8.1]
  def change
    create_table :order_status_histories do |t|
      t.references :order, null: false, foreign_key: true
      t.string :from_status
      t.string :to_status, null: false
      t.string :status_message
      t.jsonb :raw_postback, default: {}
      t.datetime :changed_at, null: false

      t.timestamps
    end

    add_index :order_status_histories, [ :order_id, :changed_at ]
  end
end
