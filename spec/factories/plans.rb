FactoryBot.define do
  factory :plan do
    name { "Free" }
    slug { "free" }
    price { 0 }
    billing_interval { "month" }
    max_strategies { 1 }
    max_screeners { 1 }
    sort_order { 0 }
    active { true }

    trait :pro do
      name { "Pro" }
      slug { "pro" }
      price { 499.00 }
      max_strategies { 10 }
      max_screeners { 10 }
      sort_order { 1 }
    end

    trait :enterprise do
      name { "Enterprise" }
      slug { "enterprise" }
      price { 0 }
      billing_interval { "custom" }
      max_strategies { -1 }
      max_screeners { -1 }
      sort_order { 2 }
    end

    trait :inactive do
      active { false }
    end
  end
end
