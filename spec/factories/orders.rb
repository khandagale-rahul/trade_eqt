FactoryBot.define do
  factory :order do
    association :user
    association :instrument, :tradeable
    association :api_configuration

    transaction_type { "buy" }
    order_type { "market" }
    product_type { "intraday" }
    quantity { 1 }
    exchange { "nse" }
    status { "pending" }
    validity { "day" }

    trait :with_strategy do
      association :strategy
    end

    trait :limit do
      order_type { "limit" }
      price { 100.50 }
    end

    trait :sl do
      order_type { "sl" }
      price { 100.00 }
      trigger_price { 99.50 }
    end

    trait :sl_m do
      order_type { "sl_m" }
      trigger_price { 99.50 }
    end

    trait :placed do
      status { "placed" }
      broker_order_id { SecureRandom.alphanumeric(15) }
      placed_at { Time.current }
      status_changed_at { Time.current }
    end

    trait :open do
      status { "open" }
      broker_order_id { SecureRandom.alphanumeric(15) }
      placed_at { 1.minute.ago }
      status_changed_at { Time.current }
    end

    trait :completed do
      status { "completed" }
      broker_order_id { SecureRandom.alphanumeric(15) }
      placed_at { 5.minutes.ago }
      status_changed_at { Time.current }
      filled_quantity { 1 }
      average_price { 100.25 }
    end

    trait :rejected do
      status { "rejected" }
      status_message { "Insufficient funds" }
      status_changed_at { Time.current }
    end

    trait :cancelled do
      status { "cancelled" }
      broker_order_id { SecureRandom.alphanumeric(15) }
      placed_at { 5.minutes.ago }
      status_changed_at { Time.current }
    end

    trait :sell do
      transaction_type { "sell" }
    end
  end
end
