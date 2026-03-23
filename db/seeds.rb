# This file should ensure the existence of records required to run the application in every environment (production,
# development, test). The code here should be idempotent so that it can be executed at any point in every environment.
# The data can then be loaded with the bin/rails db:seed command (or created alongside the database with db:setup).
#
# Example:
#
#   ["Action", "Comedy", "Drama", "Horror"].each do |genre_name|
#     MovieGenre.find_or_create_by!(name: genre_name)
#   end

# Plans
[
  {
    name: "Free", slug: "free", price: 0, billing_interval: "month",
    max_strategies: 1, max_screeners: 1, sort_order: 0,
    features: [ "1 Strategy", "Basic Screeners", "Manual Execution", "Community Support" ]
  },
  {
    name: "Pro", slug: "pro", price: 499.00, billing_interval: "month",
    max_strategies: 10, max_screeners: 10, sort_order: 1,
    features: [ "10 Strategies", "Advanced Screeners", "Auto Execution", "Priority Support" ]
  },
  {
    name: "Enterprise", slug: "enterprise", price: 0, billing_interval: "custom",
    max_strategies: -1, max_screeners: -1, sort_order: 2,
    features: [ "Unlimited Strategies", "Custom Indicators", "Dedicated Infrastructure", "24/7 Support" ]
  }
].each do |attrs|
  plan = Plan.find_or_initialize_by(slug: attrs[:slug])
  plan.assign_attributes(attrs)
  plan.save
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
