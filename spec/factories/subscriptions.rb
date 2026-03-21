FactoryBot.define do
  factory :subscription do
    association :user
    association :plan
    status { :active }
    started_at { Time.current }

    trait :trialing do
      status { :trialing }
      expires_at { 14.days.from_now }
    end

    trait :expired do
      status { :expired }
      started_at { 2.months.ago }
      expires_at { 1.day.ago }
    end

    trait :cancelled do
      status { :cancelled }
      cancelled_at { 1.day.ago }
      cancellation_reason { "Downgraded" }
    end
  end
end
