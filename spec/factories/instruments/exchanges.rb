FactoryBot.define do
  factory :instruments_exchange, class: 'Instruments::Exchange' do
    instrument
    exchange { :nse }
    lot_size { 1 }
    tick_size { 0.05 }
    sequence(:token) { |n| "#{n}" }

    trait :bse do
      exchange { :bse }
    end
  end
end
