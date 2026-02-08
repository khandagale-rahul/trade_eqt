FactoryBot.define do
  factory :trade do
    association :order, :completed

    transaction_type { "buy" }
    quantity { 1 }
    price { 100.25 }
    traded_at { Time.current }
    reference_number { SecureRandom.alphanumeric(12) }

    trait :sell do
      transaction_type { "sell" }
    end
  end
end
