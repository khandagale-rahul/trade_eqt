FactoryBot.define do
  factory :user do
    sequence(:email_address) { |n| "user#{n}@example.com" }
    password { "ValidPassword123!" }
    full_name { "Test User" }
    active { true }

    trait :admin do
      admin { true }
    end

    trait :inactive do
      active { false }
    end
  end
end
