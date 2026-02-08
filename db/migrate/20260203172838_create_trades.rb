class CreateTrades < ActiveRecord::Migration[8.1]
  def change
    create_table :trades do |t|
      t.references :order, null: false, foreign_key: true
      t.string :reference_number
      t.string :exchange_reference_number
      t.integer :quantity, null: false
      t.decimal :price, precision: 15, scale: 2, null: false
      t.integer :transaction_type, null: false
      t.datetime :traded_at, null: false
      t.jsonb :broker_data, default: {}

      t.timestamps
    end
  end
end
