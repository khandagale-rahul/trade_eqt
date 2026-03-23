# Usage: bin/rails runner script/seed_plans.rb
#
# Creates or fully updates plan records to match the definitions below.
# Run this intentionally when plan defaults need to be reset or a new plan is added.
# Unlike db/seeds.rb, this WILL overwrite existing plan data.

[
  {
    name: "Free", slug: "free", price: 0, billing_interval: "month",
    max_strategies: 1, max_live_strategies: 1, max_simulation_strategies: 1,
    max_screeners: 1, max_api_configurations: 1, max_orders_per_day: 5,
    historical_data_days: 30, max_screener_scans: 5, max_screener_scan_interval: 60,
    notifications_enabled: false, telegram_notifications_enabled: false,
    email_notifications_enabled: false, push_notifications_enabled: false,
    sort_order: 0
  },
  {
    name: "Paper", slug: "paper", price: 100.00, billing_interval: "month",
    max_strategies: 10, max_live_strategies: 0, max_simulation_strategies: 10,
    max_screeners: 1, max_api_configurations: 1, max_orders_per_day: 50,
    historical_data_days: 30, max_screener_scans: 10, max_screener_scan_interval: 60,
    notifications_enabled: false, telegram_notifications_enabled: false,
    email_notifications_enabled: false, push_notifications_enabled: false,
    sort_order: 1
  },
  {
    name: "Pro", slug: "pro", price: 149.00, billing_interval: "month",
    max_strategies: 5, max_live_strategies: 3, max_simulation_strategies: 5,
    max_screeners: 5, max_api_configurations: 2, max_orders_per_day: 50,
    historical_data_days: 365, max_screener_scans: 25, max_screener_scan_interval: 60,
    notifications_enabled: true, telegram_notifications_enabled: true,
    email_notifications_enabled: false, push_notifications_enabled: false,
    sort_order: 2
  },
  {
    name: "Pro +", slug: "pro plus", price: 249.00, billing_interval: "month",
    max_strategies: 10, max_live_strategies: 5, max_simulation_strategies: 10,
    max_screeners: 10, max_api_configurations: 3, max_orders_per_day: 100,
    historical_data_days: 365, max_screener_scans: 50, max_screener_scan_interval: 60,
    notifications_enabled: true, telegram_notifications_enabled: true,
    email_notifications_enabled: true, push_notifications_enabled: false,
    sort_order: 3
  },
  {
    name: "Enterprise", slug: "enterprise", price: 0, billing_interval: "custom",
    max_strategies: -1, max_live_strategies: -1, max_simulation_strategies: -1,
    max_screeners: -1, max_api_configurations: -1, max_orders_per_day: -1,
    historical_data_days: -1, max_screener_scans: -1, max_screener_scan_interval: 60,
    notifications_enabled: true, telegram_notifications_enabled: true,
    email_notifications_enabled: true, push_notifications_enabled: true,
    sort_order: 4
  }
].each do |attrs|
  plan = Plan.find_or_initialize_by(slug: attrs[:slug])
  plan.assign_attributes(attrs)
  plan.save!
  puts "#{plan.saved_changes.any? ? (plan.previously_new_record? ? 'Created' : 'Updated') : 'Unchanged'}: #{plan.name}"
end
