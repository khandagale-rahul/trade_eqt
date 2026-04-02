# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_04_03_002926) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "api_configurations", force: :cascade do |t|
    t.string "access_token"
    t.string "api_key", null: false
    t.integer "api_name", null: false
    t.string "api_secret", null: false
    t.datetime "created_at", null: false
    t.datetime "oauth_authorized_at"
    t.string "oauth_state"
    t.string "public_uid", limit: 16, null: false
    t.datetime "token_expires_at"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["api_name"], name: "index_api_configurations_on_api_name"
    t.index ["public_uid"], name: "index_api_configurations_on_public_uid", unique: true
    t.index ["user_id", "api_name"], name: "index_api_configurations_on_user_id_and_api_name", unique: true
    t.index ["user_id"], name: "index_api_configurations_on_user_id"
  end

  create_table "backtests", force: :cascade do |t|
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.integer "daily_max_entries"
    t.date "end_date", null: false
    t.text "entry_rule", null: false
    t.text "error_message"
    t.text "exit_rule", null: false
    t.decimal "max_margin_per_order", precision: 15, scale: 2
    t.string "name", null: false
    t.integer "position_type", default: 1, null: false
    t.integer "quantity"
    t.integer "quantity_mode", default: 2, null: false
    t.date "start_date", null: false
    t.datetime "started_at"
    t.integer "status", default: 0, null: false
    t.boolean "stop_loss_enabled", default: false
    t.decimal "stop_loss_percentage", precision: 5, scale: 2
    t.jsonb "summary_stats", default: {}
    t.decimal "trail_percentage", precision: 5, scale: 2
    t.decimal "trail_step_percentage", precision: 5, scale: 2
    t.boolean "trailing_sl_enabled", default: false, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["user_id"], name: "index_backtests_on_user_id"
  end

  create_table "backtests_instruments", force: :cascade do |t|
    t.bigint "backtest_id", null: false
    t.datetime "created_at", null: false
    t.bigint "instrument_id", null: false
    t.datetime "updated_at", null: false
    t.index ["backtest_id", "instrument_id"], name: "index_backtests_instruments_on_backtest_id_and_instrument_id", unique: true
    t.index ["backtest_id"], name: "index_backtests_instruments_on_backtest_id"
    t.index ["instrument_id"], name: "index_backtests_instruments_on_instrument_id"
  end

  create_table "backtests_trades", force: :cascade do |t|
    t.bigint "backtest_id", null: false
    t.datetime "created_at", null: false
    t.decimal "entry_price", precision: 15, scale: 6, null: false
    t.datetime "entry_timestamp", null: false
    t.decimal "exit_price", precision: 15, scale: 6
    t.integer "exit_reason"
    t.datetime "exit_timestamp"
    t.bigint "instrument_id", null: false
    t.decimal "pnl", precision: 15, scale: 6
    t.decimal "pnl_percentage", precision: 10, scale: 4
    t.integer "position_type", null: false
    t.integer "quantity", default: 0, null: false
    t.decimal "stop_loss_trigger_price", precision: 15, scale: 6
    t.datetime "updated_at", null: false
    t.index ["backtest_id", "instrument_id"], name: "index_backtests_trades_on_backtest_id_and_instrument_id"
    t.index ["backtest_id"], name: "index_backtests_trades_on_backtest_id"
    t.index ["instrument_id"], name: "index_backtests_trades_on_instrument_id"
  end

  create_table "instruments", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "exchange", null: false
    t.string "exchange_token"
    t.string "isin", null: false
    t.integer "lot_size"
    t.boolean "mis_eligible", default: false, null: false
    t.string "name", null: false
    t.string "public_uid", limit: 16, null: false
    t.integer "status", default: 1, null: false
    t.string "symbol", null: false
    t.decimal "tick_size", precision: 10, scale: 2
    t.datetime "updated_at", null: false
    t.string "zerodha_token"
    t.index ["isin", "exchange"], name: "index_instruments_on_isin_and_exchange", unique: true
    t.index ["mis_eligible"], name: "index_instruments_on_mis_eligible"
    t.index ["public_uid"], name: "index_instruments_on_public_uid", unique: true
    t.index ["zerodha_token"], name: "index_instruments_on_zerodha_token"
  end

  create_table "instruments_historical_candles", force: :cascade do |t|
    t.decimal "close", precision: 15, scale: 6, null: false
    t.datetime "created_at", null: false
    t.decimal "high", precision: 15, scale: 6, null: false
    t.bigint "instrument_id", null: false
    t.integer "interval", limit: 2, null: false
    t.decimal "low", precision: 15, scale: 6, null: false
    t.decimal "open", precision: 15, scale: 6, null: false
    t.bigint "open_interest"
    t.datetime "timestamp", null: false
    t.datetime "updated_at", null: false
    t.bigint "volume", default: 0
    t.index ["instrument_id", "interval", "timestamp"], name: "idx_hist_candles_instrument_interval_time", unique: true
    t.index ["instrument_id"], name: "index_instruments_historical_candles_on_instrument_id"
  end

  create_table "market_indices", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "exchange", null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.index ["title", "exchange"], name: "index_market_indices_on_title_and_exchange", unique: true
  end

  create_table "market_indices_instruments", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "instrument_id", null: false
    t.bigint "market_index_id", null: false
    t.datetime "updated_at", null: false
    t.index ["instrument_id"], name: "index_market_indices_instruments_on_instrument_id"
    t.index ["market_index_id", "instrument_id"], name: "idx_on_market_index_id_instrument_id_cfd4a639d5", unique: true
    t.index ["market_index_id"], name: "index_market_indices_instruments_on_market_index_id"
  end

  create_table "notifications", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "message"
    t.bigint "notifiable_id", null: false
    t.string "notifiable_type", null: false
    t.string "public_uid", limit: 16, null: false
    t.bigint "recipient_id"
    t.string "recipient_type"
    t.string "status"
    t.string "type", null: false
    t.datetime "updated_at", null: false
    t.index ["notifiable_type", "notifiable_id"], name: "index_notifications_on_notifiable"
    t.index ["public_uid"], name: "index_notifications_on_public_uid", unique: true
    t.index ["recipient_type", "recipient_id"], name: "index_notifications_on_recipient"
  end

  create_table "order_charges", force: :cascade do |t|
    t.jsonb "broker_data", default: {}
    t.decimal "brokerage", precision: 12, scale: 4, default: "0.0", null: false
    t.decimal "clearing_charge", precision: 12, scale: 4, default: "0.0", null: false
    t.datetime "created_at", null: false
    t.decimal "exchange_turnover_charge", precision: 12, scale: 4, default: "0.0", null: false
    t.decimal "gst_cgst", precision: 12, scale: 4, default: "0.0", null: false
    t.decimal "gst_igst", precision: 12, scale: 4, default: "0.0", null: false
    t.decimal "gst_sgst", precision: 12, scale: 4, default: "0.0", null: false
    t.decimal "gst_total", precision: 12, scale: 4, default: "0.0", null: false
    t.bigint "order_id", null: false
    t.decimal "sebi_turnover_charge", precision: 12, scale: 4, default: "0.0", null: false
    t.decimal "stamp_duty", precision: 12, scale: 4, default: "0.0", null: false
    t.decimal "total", precision: 12, scale: 4, default: "0.0", null: false
    t.decimal "transaction_tax", precision: 12, scale: 4, default: "0.0", null: false
    t.string "transaction_tax_type", null: false
    t.datetime "updated_at", null: false
    t.index ["order_id"], name: "index_order_charges_on_order_id", unique: true
  end

  create_table "order_status_histories", force: :cascade do |t|
    t.datetime "changed_at", null: false
    t.datetime "created_at", null: false
    t.string "from_status"
    t.bigint "order_id", null: false
    t.jsonb "raw_postback", default: {}
    t.string "status_message"
    t.string "to_status", null: false
    t.datetime "updated_at", null: false
    t.index ["order_id", "changed_at"], name: "index_order_status_histories_on_order_id_and_changed_at"
    t.index ["order_id"], name: "index_order_status_histories_on_order_id"
  end

  create_table "orders", force: :cascade do |t|
    t.bigint "api_configuration_id", null: false
    t.decimal "average_price", precision: 15, scale: 2
    t.string "broker_order_id"
    t.jsonb "broker_params", default: {}
    t.jsonb "broker_response", default: {}
    t.integer "cancelled_quantity", default: 0
    t.datetime "created_at", null: false
    t.integer "disclosed_quantity", default: 0
    t.integer "exchange", null: false
    t.string "exchange_order_id"
    t.datetime "exchange_timestamp"
    t.integer "filled_quantity", default: 0
    t.bigint "instrument_id", null: false
    t.datetime "last_updated_at"
    t.jsonb "metadata", default: {}
    t.integer "modify_count", default: 0, null: false
    t.integer "order_type", null: false
    t.bigint "parent_order_id"
    t.integer "pending_quantity"
    t.datetime "placed_at"
    t.decimal "price", precision: 15, scale: 2
    t.integer "product_type", null: false
    t.integer "quantity", null: false
    t.bigint "rule_executions_instrument_id"
    t.string "status", default: "pending", null: false
    t.datetime "status_changed_at"
    t.string "status_message"
    t.boolean "stop_loss", default: false, null: false
    t.bigint "strategies_execution_id"
    t.bigint "strategy_id"
    t.string "tag", limit: 20
    t.integer "transaction_type", null: false
    t.decimal "trigger_price", precision: 15, scale: 2
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.integer "validity", null: false
    t.index ["api_configuration_id"], name: "index_orders_on_api_configuration_id"
    t.index ["broker_order_id"], name: "index_orders_on_broker_order_id"
    t.index ["instrument_id"], name: "index_orders_on_instrument_id"
    t.index ["parent_order_id"], name: "index_orders_on_parent_order_id"
    t.index ["rule_executions_instrument_id"], name: "index_orders_on_rule_executions_instrument_id"
    t.index ["status"], name: "index_orders_on_status"
    t.index ["stop_loss"], name: "index_orders_stop_loss_true", where: "(stop_loss = true)"
    t.index ["strategies_execution_id", "instrument_id", "transaction_type", "stop_loss"], name: "index_orders_on_execution_instrument_transaction", unique: true, where: "((strategies_execution_id IS NOT NULL) AND ((status)::text <> ALL (ARRAY[('cancelled'::character varying)::text, ('rejected'::character varying)::text])))"
    t.index ["strategies_execution_id"], name: "index_orders_on_strategies_execution_id"
    t.index ["strategy_id", "status"], name: "index_orders_on_strategy_id_and_status"
    t.index ["strategy_id"], name: "index_orders_on_strategy_id"
    t.index ["user_id", "status"], name: "index_orders_on_user_id_and_status"
    t.index ["user_id"], name: "index_orders_on_user_id"
  end

  create_table "page_visits", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "ip_address"
    t.string "path", null: false
    t.string "referrer"
    t.bigint "session_id"
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.bigint "user_id"
    t.index ["created_at"], name: "index_page_visits_on_created_at"
    t.index ["ip_address"], name: "index_page_visits_on_ip_address"
    t.index ["path"], name: "index_page_visits_on_path"
    t.index ["user_id"], name: "index_page_visits_on_user_id"
  end

  create_table "plans", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.string "billing_interval", default: "month", null: false
    t.datetime "created_at", null: false
    t.boolean "email_notifications_enabled", default: false, null: false
    t.integer "historical_data_days", default: 30, null: false
    t.integer "max_api_configurations", default: 1, null: false
    t.integer "max_live_strategies", default: 1, null: false
    t.integer "max_orders_per_day", default: 5, null: false
    t.integer "max_screener_scan_interval", default: 60, null: false
    t.integer "max_screener_scans", default: 5, null: false
    t.integer "max_screeners", default: 1, null: false
    t.integer "max_simulation_strategies", default: 1, null: false
    t.integer "max_strategies", default: 1, null: false
    t.string "name", null: false
    t.decimal "price", precision: 10, scale: 2, default: "0.0", null: false
    t.boolean "push_notifications_enabled", default: false, null: false
    t.string "slug", null: false
    t.integer "sort_order", default: 0, null: false
    t.integer "subscriptions_count", default: 0, null: false
    t.boolean "telegram_notifications_enabled", default: false, null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_plans_on_slug", unique: true
  end

  create_table "rule_executions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "executed_raw_rule", null: false
    t.decimal "execution_time_in_seconds", precision: 20, scale: 10
    t.bigint "source_id", null: false
    t.string "source_type", null: false
    t.string "system_tag"
    t.datetime "updated_at", null: false
    t.index ["source_type", "source_id"], name: "index_rule_executions_on_source"
  end

  create_table "rule_executions_instruments", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "instrument_id", null: false
    t.bigint "rule_execution_id", null: false
    t.datetime "updated_at", null: false
    t.index ["instrument_id"], name: "index_rule_executions_instruments_on_instrument_id"
    t.index ["rule_execution_id"], name: "index_rule_executions_instruments_on_rule_execution_id"
  end

  create_table "screeners", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.string "name", null: false
    t.string "public_uid", limit: 16, null: false
    t.text "raw_rules"
    t.string "status"
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["public_uid"], name: "index_screeners_on_public_uid", unique: true
    t.index ["user_id"], name: "index_screeners_on_user_id"
  end

  create_table "sessions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "ip_address"
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.bigint "user_id", null: false
    t.index ["user_id"], name: "index_sessions_on_user_id"
  end

  create_table "strategies", force: :cascade do |t|
    t.bigint "api_configuration_id"
    t.datetime "created_at", null: false
    t.integer "daily_max_entry", default: 5, null: false
    t.text "description"
    t.integer "entry_order_type", default: 2, null: false
    t.text "entry_rule"
    t.integer "exit_order_type", default: 3, null: false
    t.text "exit_rule"
    t.decimal "max_margin_per_order", precision: 12, scale: 2
    t.string "name"
    t.integer "position_type", default: 1, null: false
    t.string "pre_scan_type"
    t.integer "product_type", null: false
    t.string "public_uid", limit: 16, null: false
    t.integer "quantity"
    t.integer "quantity_mode", default: 1, null: false
    t.time "run_screener_at"
    t.bigint "screener_id"
    t.string "status", null: false
    t.boolean "stop_loss_enabled", default: false, null: false
    t.decimal "stop_loss_percentage", precision: 5, scale: 2
    t.decimal "trail_percentage", precision: 5, scale: 2
    t.decimal "trail_step_percentage", precision: 5, scale: 2
    t.boolean "trailing_sl_enabled", default: false, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["api_configuration_id"], name: "index_strategies_on_api_configuration_id"
    t.index ["public_uid"], name: "index_strategies_on_public_uid", unique: true
    t.index ["screener_id"], name: "index_strategies_on_screener_id"
    t.index ["user_id"], name: "index_strategies_on_user_id"
  end

  create_table "strategies_executions", force: :cascade do |t|
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.integer "entry_rule_execution_count", default: 0
    t.integer "exit_rule_execution_count", default: 0
    t.datetime "initiated_at"
    t.integer "status"
    t.bigint "strategy_id", null: false
    t.datetime "updated_at", null: false
    t.index ["status"], name: "index_strategies_executions_on_status"
    t.index ["strategy_id"], name: "index_strategies_executions_on_strategy_id"
  end

  create_table "subscriptions", force: :cascade do |t|
    t.string "cancellation_reason"
    t.datetime "cancelled_at"
    t.datetime "created_at", null: false
    t.datetime "expires_at"
    t.bigint "plan_id", null: false
    t.string "razorpay_subscription_id"
    t.datetime "started_at", null: false
    t.integer "status", default: 0, null: false
    t.datetime "updated_at", null: false
    t.bigint "user_id", null: false
    t.index ["plan_id"], name: "index_subscriptions_on_plan_id"
    t.index ["user_id", "status"], name: "index_subscriptions_on_user_id_and_status"
    t.index ["user_id"], name: "index_subscriptions_on_user_id"
  end

  create_table "trades", force: :cascade do |t|
    t.jsonb "broker_data", default: {}
    t.datetime "created_at", null: false
    t.string "exchange_reference_number"
    t.bigint "order_id", null: false
    t.decimal "price", precision: 15, scale: 2, null: false
    t.integer "quantity", null: false
    t.string "reference_number"
    t.datetime "traded_at", null: false
    t.integer "transaction_type", null: false
    t.datetime "updated_at", null: false
    t.index ["order_id"], name: "index_trades_on_order_id"
  end

  create_table "trading_days", force: :cascade do |t|
    t.boolean "active", null: false
    t.integer "category", default: 0
    t.datetime "created_at", null: false
    t.date "date", null: false
    t.string "description"
    t.datetime "updated_at", null: false
    t.index ["date", "active"], name: "index_trading_days_on_date_and_active"
    t.index ["date"], name: "index_trading_days_on_date", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.boolean "admin", default: false, null: false
    t.datetime "created_at", null: false
    t.string "email_address", null: false
    t.boolean "email_verified", default: false, null: false
    t.string "full_name", null: false
    t.string "password_digest"
    t.string "provider"
    t.string "public_uid", limit: 16, null: false
    t.string "telegram_chat_id"
    t.string "telegram_connect_token"
    t.boolean "telegram_notification_enabled", default: false, null: false
    t.string "uid"
    t.datetime "updated_at", null: false
    t.index ["admin"], name: "index_users_on_admin"
    t.index ["email_address"], name: "index_users_on_email_address", unique: true
    t.index ["provider", "uid"], name: "index_users_on_provider_and_uid", unique: true, where: "(provider IS NOT NULL)"
    t.index ["public_uid"], name: "index_users_on_public_uid", unique: true
    t.index ["telegram_connect_token"], name: "index_users_on_telegram_connect_token", unique: true
  end

  create_table "versions", force: :cascade do |t|
    t.datetime "created_at"
    t.string "event", null: false
    t.bigint "item_id", null: false
    t.string "item_type", null: false
    t.text "object"
    t.text "object_changes"
    t.string "whodunnit"
    t.index ["item_type", "item_id"], name: "index_versions_on_item_type_and_item_id"
  end

  add_foreign_key "api_configurations", "users"
  add_foreign_key "backtests", "users"
  add_foreign_key "backtests_instruments", "backtests"
  add_foreign_key "backtests_instruments", "instruments"
  add_foreign_key "backtests_trades", "backtests"
  add_foreign_key "backtests_trades", "instruments"
  add_foreign_key "instruments_historical_candles", "instruments"
  add_foreign_key "market_indices_instruments", "instruments"
  add_foreign_key "market_indices_instruments", "market_indices"
  add_foreign_key "order_charges", "orders"
  add_foreign_key "order_status_histories", "orders"
  add_foreign_key "orders", "api_configurations"
  add_foreign_key "orders", "instruments"
  add_foreign_key "orders", "orders", column: "parent_order_id"
  add_foreign_key "orders", "rule_executions_instruments"
  add_foreign_key "orders", "strategies"
  add_foreign_key "orders", "strategies_executions"
  add_foreign_key "orders", "users"
  add_foreign_key "rule_executions_instruments", "instruments"
  add_foreign_key "rule_executions_instruments", "rule_executions"
  add_foreign_key "screeners", "users"
  add_foreign_key "sessions", "users"
  add_foreign_key "strategies", "api_configurations"
  add_foreign_key "strategies", "screeners"
  add_foreign_key "strategies", "users"
  add_foreign_key "strategies_executions", "strategies"
  add_foreign_key "subscriptions", "plans"
  add_foreign_key "subscriptions", "users"
  add_foreign_key "trades", "orders"
end
