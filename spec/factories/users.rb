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

    trait :oauth do
      provider { "google_oauth2" }
      sequence(:uid) { |n| "google_uid_#{n}" }
      password { nil }
      password_confirmation { nil }
      email_verified { true }
    end
  end
end
