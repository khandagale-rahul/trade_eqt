FactoryBot.define do
  factory :api_configuration do
    association :user, :admin
    api_name { :zerodha }
    sequence(:api_key) { |n| "api_key_#{n}" }
    sequence(:api_secret) { |n| "api_secret_#{n}" }
    oauth_authorized_at { nil }
    access_token { nil }
    token_expires_at { nil }

    trait :zerodha do
      api_name { :zerodha }
    end

    trait :authorized do
      oauth_authorized_at { 1.hour.ago }
      access_token { SecureRandom.hex(32) }
      token_expires_at { 1.day.from_now }
    end
  end
end
