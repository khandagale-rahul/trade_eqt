FactoryBot.define do
  factory :trading_day do
    date { Date.current }
    active { false }
    category { :holiday }
    description { "Market Holiday" }

    trait :active_weekend do
      active { true }
      category { :special_session }
      description { "Special Weekend Session" }
    end

    trait :weekday_holiday do
      active { false }
      category { :holiday }
    end
  end
end
