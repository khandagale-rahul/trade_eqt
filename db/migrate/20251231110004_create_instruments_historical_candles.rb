class CreateInstrumentsHistoricalCandles < ActiveRecord::Migration[8.1]
  def change
    create_table :instruments_historical_candles do |t|
      t.references :instrument, null: false, foreign_key: true
      t.integer :interval, null: false, limit: 2
      t.datetime :timestamp, null: false
      t.decimal :open, precision: 15, scale: 6, null: false
      t.decimal :high, precision: 15, scale: 6, null: false
      t.decimal :low, precision: 15, scale: 6, null: false
      t.decimal :close, precision: 15, scale: 6, null: false
      t.bigint :volume, null: false
      t.bigint :open_interest

      t.timestamps
    end

    add_index :instruments_historical_candles, [ :instrument_id, :interval, :timestamp ], unique: true, name: "idx_hist_candles_instrument_interval_time"

    # For fast time series queries
    add_index :instruments_historical_candles, [ :instrument_id, :interval, :timestamp ], order: { timestamp: :desc }, name: "idx_hist_candles_query"
  end
end
