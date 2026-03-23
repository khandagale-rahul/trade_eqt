class AddScreenerScanLimitsToPlans < ActiveRecord::Migration[8.1]
  def change
    add_column :plans, :max_screener_scans, :integer, null: false, default: 5
    add_column :plans, :max_screener_scan_interval, :integer, null: false, default: 60
  end
end
