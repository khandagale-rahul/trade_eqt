class CreateInstrumentsExchanges < ActiveRecord::Migration[8.1]
  def change
    create_table :instruments_exchanges do |t|
      t.references :instrument, null: false, foreign_key: true
      t.integer :exchange, null: false
      t.string :token, null: false
      t.integer :lot_size, null: false
      t.decimal :tick_size, null: false, precision: 10, scale: 2

      t.timestamps
    end

    add_index :instruments_exchanges, [ :instrument_id, :exchange ], unique: true
  end
end
