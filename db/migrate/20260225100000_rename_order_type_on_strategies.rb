class RenameOrderTypeOnStrategies < ActiveRecord::Migration[8.1]
  def up
    rename_column :strategies, :order_type, :entry_order_type
    change_column_null :strategies, :entry_order_type, false
    change_column_default :strategies, :entry_order_type, 2  # limit
    add_column :strategies, :exit_order_type, :integer
    execute "UPDATE strategies SET exit_order_type = 4 WHERE exit_order_type IS NULL"
    change_column_null :strategies, :exit_order_type, false, 3
    change_column_default :strategies, :exit_order_type, 3  # sl
  end

  def down
    rename_column :strategies, :entry_order_type, :order_type
    remove_column :strategies, :exit_order_type
  end
end
