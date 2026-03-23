class CreatePlansAndSubscriptions < ActiveRecord::Migration[8.1]
  def change
    create_table :plans do |t|
      t.string  :name,                null: false
      t.string  :slug,                null: false
      t.decimal :price,               null: false, default: 0, precision: 10, scale: 2
      t.string  :billing_interval,    null: false, default: "month"
      t.integer :max_strategies,               null: false, default: 1
      t.integer :max_live_strategies,          null: false, default: 1
      t.integer :max_simulation_strategies,    null: false, default: 1
      t.integer :max_screeners,                null: false, default: 1
      t.integer :max_api_configurations,       null: false, default: 1
      t.integer :max_orders_per_day,           null: false, default: 5
      t.integer :historical_data_days,         null: false, default: 30
      t.boolean :telegram_notifications_enabled, null: false, default: false
      t.boolean :email_notifications_enabled,  null: false, default: false
      t.boolean :push_notifications_enabled,   null: false, default: false
      t.integer :sort_order,                   null: false, default: 0
      t.boolean :active,                       null: false, default: true
      t.integer :subscriptions_count,          null: false, default: 0
      t.integer :max_screener_scans,           null: false, default: 5
      t.integer :max_screener_scan_interval,   null: false, default: 60
      t.timestamps

      t.index :slug, unique: true
    end

    create_table :subscriptions do |t|
      t.references :user, null: false, foreign_key: true
      t.references :plan, null: false, foreign_key: true
      t.integer  :status,                   null: false, default: 0
      t.datetime :started_at,               null: false
      t.datetime :expires_at
      t.datetime :cancelled_at
      t.string   :cancellation_reason
      t.string   :razorpay_subscription_id
      t.timestamps

      t.index [ :user_id, :status ]
    end
  end
end
