class CreateMarketIndices < ActiveRecord::Migration[8.1]
  def change
    create_table :market_indices do |t|
      t.string :title, null: false
      t.integer :exchange, null: false

      t.timestamps
    end

    add_index :market_indices, [ :title, :exchange ], unique: true
  end
end
