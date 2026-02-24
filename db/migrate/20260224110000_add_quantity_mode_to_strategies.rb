class AddQuantityModeToStrategies < ActiveRecord::Migration[8.1]
  def up
    add_column :strategies, :max_margin_per_order, :decimal, precision: 12, scale: 2
    add_column :strategies, :quantity_mode, :integer, null: false, default: 1

    # Strategies with both quantity and max_margin → margin_capped (3)
    execute <<~SQL
      UPDATE strategies
      SET quantity_mode = 3
      WHERE max_margin_per_order IS NOT NULL AND quantity IS NOT NULL
    SQL

    # Strategies with only quantity (no margin) → fixed (2)
    execute <<~SQL
      UPDATE strategies
      SET quantity_mode = 2
      WHERE max_margin_per_order IS NULL AND quantity IS NOT NULL
    SQL

    # Remaining (no quantity, no margin) stay at default 1 (margin_based)
  end

  def down
    remove_column :strategies, :quantity_mode
    remove_column :strategies, :max_margin_per_order
  end
end
