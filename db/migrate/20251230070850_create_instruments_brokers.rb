class CreateInstrumentsBrokers < ActiveRecord::Migration[8.1]
  def change
    create_table :instruments_brokers do |t|
      t.references :instrument, null: false, foreign_key: true
      t.integer :broker, null: false
      t.integer :exchange, null: false
      t.string :token, null: false

      t.timestamps
    end

    add_index :instruments_brokers, [ :broker, :token ], unique: true
  end
end
