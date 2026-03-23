# This file should ensure the existence of records required to run the application in every environment (production,
# development, test). The code here should be idempotent so that it can be executed at any point in every environment.
# The data can then be loaded with the bin/rails db:seed command (or created alongside the database with db:setup).
#
# Example:
#
#   ["Action", "Comedy", "Drama", "Horror"].each do |genre_name|
#     MovieGenre.find_or_create_by!(name: genre_name)
#   end

# Plans — creates missing plans with defaults; existing records are left untouched
# to preserve any admin edits. To reset all plans to defaults, run:
#   bin/rails runner script/seed_plans.rb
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
    sort_order: 1
  },
  {
    name: "Pro +", slug: "pro plus", price: 249.00, billing_interval: "month",
    max_strategies: 10, max_live_strategies: 5, max_simulation_strategies: 10,
    max_screeners: 10, max_api_configurations: 3, max_orders_per_day: 100,
    historical_data_days: 365, max_screener_scans: 50, max_screener_scan_interval: 60,
    notifications_enabled: true, telegram_notifications_enabled: true,
    email_notifications_enabled: true, push_notifications_enabled: false,
    sort_order: 1
  },
  {
    name: "Enterprise", slug: "enterprise", price: 0, billing_interval: "custom",
    max_strategies: -1, max_live_strategies: -1, max_simulation_strategies: -1,
    max_screeners: -1, max_api_configurations: -1, max_orders_per_day: -1,
    historical_data_days: -1, max_screener_scans: -1, max_screener_scan_interval: 60,
    notifications_enabled: true, telegram_notifications_enabled: true,
    email_notifications_enabled: true, push_notifications_enabled: true,
    sort_order: 2
  }
].each do |attrs|
  Plan.find_or_create_by!(slug: attrs[:slug]) do |plan|
    plan.assign_attributes(attrs.except(:slug))
  end
end

# Backfill: give existing users a free subscription if they don't have one
free_plan = Plan.find_by!(slug: "free")
User.left_joins(:subscriptions).where(subscriptions: { id: nil }).find_each do |u|
  u.subscriptions.create!(plan: free_plan, status: :active, started_at: u.created_at)
end

# Create an initial admin user if it doesn't exist
user = User.find_or_initialize_by(email_address: "admin@example.com")

if user.new_record?
  user.full_name = "Admin User"
  user.password = "Admin@123"
  user.password_confirmation = "Admin@123"
  user.admin = true
  user.save!
  p "Created initial admin user with email '<admin@example.com>'"
end
