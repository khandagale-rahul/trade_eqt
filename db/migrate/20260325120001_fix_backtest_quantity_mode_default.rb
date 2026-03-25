class FixBacktestQuantityModeDefault < ActiveRecord::Migration[8.1]
  def up
    # Align enum values with Strategy model (margin_based: 1, fixed: 2).
    # Original migration had them swapped (fixed: 1, margin_based: 2).
    # Swap existing records before changing the default.
    execute <<~SQL
      UPDATE backtests
      SET quantity_mode = CASE quantity_mode
        WHEN 1 THEN 2
        WHEN 2 THEN 1
        ELSE quantity_mode
      END
    SQL
    change_column_default :backtests, :quantity_mode, from: 1, to: 2
  end

  def down
    execute <<~SQL
      UPDATE backtests
      SET quantity_mode = CASE quantity_mode
        WHEN 2 THEN 1
        WHEN 1 THEN 2
        ELSE quantity_mode
      END
    SQL
    change_column_default :backtests, :quantity_mode, from: 2, to: 1
  end
end
