class CreateTradingDays < ActiveRecord::Migration[8.1]
  def change
    create_table :trading_days do |t|
      t.date :date, null: false
      t.boolean :active, null: false
      t.string :description
      t.integer :category, default: 0

      t.timestamps
    end

    add_index :trading_days, :date, unique: true
    add_index :trading_days, [ :date, :active ]
  end
end
