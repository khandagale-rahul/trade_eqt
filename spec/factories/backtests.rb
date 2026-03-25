FactoryBot.define do
  factory :backtest do
    association :user
    sequence(:name) { |n| "Backtest #{n}" }
    entry_rule { "close('day', 1) > 100" }
    exit_rule { "close('day', 1) < 50" }
    position_type { :long }
    quantity_mode { :fixed }
    quantity { 10 }
    start_date { 30.days.ago.to_date }
    end_date { 1.day.ago.to_date }
    status { :pending }

    trait :with_stop_loss do
      stop_loss_enabled { true }
      stop_loss_percentage { 2.0 }
    end

    trait :short do
      position_type { :short }
    end

    trait :completed do
      status { :completed }
      started_at { 1.hour.ago }
      completed_at { Time.current }
      summary_stats do
        {
          total_trades: 10, winning_trades: 6, losing_trades: 4, win_rate: 60.0,
          total_pnl: 150.0, total_pnl_percentage: 5.0,
          avg_win: 50.0, avg_loss: -25.0, max_win: 100.0, max_loss: -50.0,
          profit_factor: 3.0, max_drawdown: 50.0, max_drawdown_percentage: 2.0,
          sharpe_ratio: 1.5, expectancy: 20.0, avg_trade_duration: 3600
        }
      end
    end

    trait :failed do
      status { :failed }
      error_message { "Something went wrong" }
    end
  end

  factory :backtests_instrument, class: "Backtests::Instrument" do
    association :backtest
    association :instrument
  end

  factory :backtests_trade, class: "Backtests::Trade" do
    association :backtest
    association :instrument
    position_type { :long }
    quantity { 10 }
    entry_price { 100.0 }
    entry_timestamp { 1.day.ago }
    exit_price { 110.0 }
    exit_timestamp { 1.day.ago + 2.hours }
    exit_reason { :rule }
    pnl { 10.0 }
    pnl_percentage { 10.0 }
  end
end
