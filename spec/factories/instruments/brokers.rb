FactoryBot.define do
  factory :instruments_broker, class: 'Instruments::Broker' do
    association :instrument
    broker { 'zerodha' }
    exchange { 'nse' }
    sequence(:token) { |n| "#{n}" }

    trait :bse do
      exchange { 'bse' }
    end

    trait :zerodha do
      broker { 'zerodha' }
    end
  end
end
