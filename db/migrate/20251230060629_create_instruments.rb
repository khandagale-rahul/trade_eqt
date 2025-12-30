class CreateInstruments < ActiveRecord::Migration[8.1]
  def change
    create_table :instruments do |t|
      t.string :isin, null: false
      t.string :name, null: false
      t.string :symbol, null: false
      t.integer :status, null: false, default: 1
      t.timestamps
    end

    add_index :instruments, :isin, unique: true
  end
end
