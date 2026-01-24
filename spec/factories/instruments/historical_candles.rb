FactoryBot.define do
  factory :instruments_historical_candle, class: 'Instruments::HistoricalCandle' do
    association :instrument
    interval { 'day' }
    timestamp { 1.day.ago }
    open { 100.0 }
    high { 110.0 }
    low { 95.0 }
    close { 105.0 }
    volume { 1000000 }
    open_interest { 0 }

    trait :minute do
      interval { 'minute' }
    end

    trait :five_minute do
      interval { '5minute' }
    end

    trait :fifteen_minute do
      interval { '15minute' }
    end

    trait :thirty_minute do
      interval { '30minute' }
    end

    trait :hour do
      interval { '60minute' }
    end
  end
end
