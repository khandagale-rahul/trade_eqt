FactoryBot.define do
  factory :plan do
    name { "Free" }
    slug { "free" }
    price { 0 }
    billing_interval { "month" }
    max_strategies { 1 }
    max_live_strategies { 1 }
    max_simulation_strategies { 1 }
    max_screeners { 1 }
    max_api_configurations { 1 }
    max_orders_per_day { 5 }
    historical_data_days { 30 }
    max_screener_scans { 5 }
    max_screener_scan_interval { 60 }
    notifications_enabled { false }
    telegram_notifications_enabled { false }
    email_notifications_enabled { false }
    push_notifications_enabled { false }
    sort_order { 0 }
    active { true }

    trait :paper do
      name { "Paper" }
      slug { "paper" }
      price { 100.00 }
      max_strategies { 10 }
      max_live_strategies { 0 }
      max_simulation_strategies { 10 }
      max_orders_per_day { 50 }
      max_screener_scans { 10 }
      sort_order { 1 }
    end

    trait :pro do
      name { "Pro" }
      slug { "pro" }
      price { 499.00 }
      max_strategies { 5 }
      max_live_strategies { 3 }
      max_simulation_strategies { 5 }
      max_screeners { 5 }
      max_api_configurations { 2 }
      max_orders_per_day { 50 }
      historical_data_days { 365 }
      max_screener_scans { 25 }
      notifications_enabled { true }
      telegram_notifications_enabled { true }
      sort_order { 1 }
    end

    trait :enterprise do
      name { "Enterprise" }
      slug { "enterprise" }
      price { 0 }
      billing_interval { "custom" }
      max_strategies { -1 }
      max_live_strategies { -1 }
      max_simulation_strategies { -1 }
      max_screeners { -1 }
      max_api_configurations { -1 }
      max_orders_per_day { -1 }
      historical_data_days { -1 }
      max_screener_scans { -1 }
      notifications_enabled { true }
      telegram_notifications_enabled { true }
      email_notifications_enabled { true }
      push_notifications_enabled { true }
      sort_order { 2 }
    end

    trait :inactive do
      active { false }
    end
  end
end
