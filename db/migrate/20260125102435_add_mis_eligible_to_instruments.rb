class AddMisEligibleToInstruments < ActiveRecord::Migration[8.1]
  def change
    add_column :instruments, :mis_eligible, :boolean, default: false, null: false
    add_index :instruments, :mis_eligible
  end
end
