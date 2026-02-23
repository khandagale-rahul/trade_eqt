class FlattenInstrumentsSchema < ActiveRecord::Migration[8.1]
  def up
    # Step 1: Add new columns to instruments
    add_column :instruments, :exchange, :integer, null: false, default: 1
    add_column :instruments, :exchange_token, :string
    add_column :instruments, :zerodha_token, :string
    add_column :instruments, :lot_size, :integer
    add_column :instruments, :tick_size, :decimal, precision: 10, scale: 2

    # Step 2: Swap unique index from (isin) to (isin, exchange)
    remove_index :instruments, name: "index_instruments_on_isin"
    add_index :instruments, [ :isin, :exchange ], unique: true, name: "index_instruments_on_isin_and_exchange"

    # Step 3: Add index on zerodha_token
    add_index :instruments, :zerodha_token, name: "index_instruments_on_zerodha_token"

    # Step 4: Drop old tables (FK constraints first)
    remove_foreign_key :instruments_brokers, :instruments
    remove_foreign_key :instruments_exchanges, :instruments
    drop_table :instruments_brokers
    drop_table :instruments_exchanges
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end
