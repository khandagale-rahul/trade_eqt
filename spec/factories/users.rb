FactoryBot.define do
  factory :user do
    sequence(:email_address) { |n| "user#{n}@example.com" }
    password { "ValidPassword123!" }
    full_name { "Test User" }
  end
end
