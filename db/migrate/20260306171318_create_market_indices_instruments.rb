class CreateMarketIndicesInstruments < ActiveRecord::Migration[8.1]
  def change
    create_table :market_indices_instruments do |t|
      t.references :market_index, null: false, foreign_key: true
      t.references :instrument, null: false, foreign_key: true

      t.timestamps
    end

    add_index :market_indices_instruments, [ :market_index_id, :instrument_id ], unique: true
  end
end
