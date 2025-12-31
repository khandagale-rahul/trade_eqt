class CreateScreeners < ActiveRecord::Migration[8.1]
  def change
    create_table :screeners do |t|
      t.references :user, null: false, foreign_key: true
      t.string :name, null: false
      t.text :description
      t.string :status
      t.text :raw_rules

      t.timestamps
    end
  end
end
