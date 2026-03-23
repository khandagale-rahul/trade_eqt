FactoryBot.define do
  factory :user do
    sequence(:email_address) { |n| "user#{n}@example.com" }
    password { "ValidPassword123!" }
    full_name { "Test User" }
    active { true }
    email_verified { true }

    before(:create) do
      Plan.find_or_create_by!(slug: "free") do |p|
        p.name = "Free"; p.price = 0; p.max_strategies = 1; p.max_screeners = 1; p.sort_order = 0
      end
    end

    trait :admin do
      admin { true }
    end

    trait :inactive do
      active { false }
    end

    trait :unverified do
      email_verified { false }
    end

    trait :oauth do
      provider { "google_oauth2" }
      sequence(:uid) { |n| "google_uid_#{n}" }
      password { nil }
      password_confirmation { nil }
      email_verified { true }
    end

    trait :paper_plan do
      after(:create) do |user|
        paper = Plan.find_or_create_by!(slug: "paper") do |p|
          p.name = "Paper"; p.price = 100.00; p.max_strategies = 10
          p.max_live_strategies = 0; p.max_simulation_strategies = 10
          p.max_orders_per_day = 50; p.max_screeners = 1; p.sort_order = 1
        end
        user.subscriptions.current.update_all(status: :cancelled, cancelled_at: Time.current)
        user.subscriptions.create!(plan: paper, status: :active, started_at: Time.current)
      end
    end

    trait :pro_plan do
      after(:create) do |user|
        pro = Plan.find_or_create_by!(slug: "pro") do |p|
          p.name = "Pro"; p.price = 499.00; p.max_strategies = 10; p.max_screeners = 10; p.sort_order = 1
        end
        user.subscriptions.current.update_all(status: :cancelled, cancelled_at: Time.current)
        user.subscriptions.create!(plan: pro, status: :active, started_at: Time.current)
      end
    end

    trait :enterprise_plan do
      after(:create) do |user|
        enterprise = Plan.find_or_create_by!(slug: "enterprise") do |p|
          p.name = "Enterprise"; p.price = 0; p.billing_interval = "custom"
          p.max_strategies = -1; p.max_screeners = -1; p.sort_order = 2
        end
        user.subscriptions.current.update_all(status: :cancelled, cancelled_at: Time.current)
        user.subscriptions.create!(plan: enterprise, status: :active, started_at: Time.current)
      end
    end
  end
end
