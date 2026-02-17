FactoryBot.define do
  factory :user do
    sequence(:email_address) { |n| "user#{n}@example.com" }
    password { "ValidPassword123!" }
    full_name { "Test User" }
    active { true }
    email_verified { true }

    trait :admin do
      admin { true }
    end

    trait :inactive do
      active { false }
    end

    trait :unverified do
      email_verified { false }
    end
  end
end
