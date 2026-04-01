FactoryBot.define do
  factory :instrument do
    sequence(:symbol) { |n| "STOCK#{n}" }
    sequence(:name) { |n| "Stock #{n}" }
    sequence(:isin) { |n| "INE000A0#{n.to_s.rjust(4, '0')}" }
    status { :active }
    mis_eligible { false }
    exchange { :nse }

    trait :mis_eligible do
      mis_eligible { true }
    end

    trait :tradeable do
      status { :active }
      mis_eligible { true }
      sequence(:zerodha_token) { |n| (100_000 + n).to_s }
    end

    trait :with_zerodha do
      sequence(:zerodha_token) { |n| (100_000 + n).to_s }
      sequence(:exchange_token) { |n| (10_000 + n).to_s }
      lot_size { 1 }
      tick_size { 0.05 }
    end
  end
end
