require "rails_helper"

RSpec.describe TradingEngine::Backtesting::StatsCalculator do
  describe ".call" do
    context "with no trades" do
      it "returns zero stats" do
        stats = described_class.call([])
        expect(stats[:total_trades]).to eq(0)
        expect(stats[:win_rate]).to eq(0)
        expect(stats[:total_pnl]).to eq(0)
      end
    end

    context "with winning and losing trades" do
      let(:trades) do
        [
          { pnl: 20.0, pnl_percentage: 10.0, entry_timestamp: 1.day.ago, exit_timestamp: 1.day.ago + 1.hour },
          { pnl: 30.0, pnl_percentage: 15.0, entry_timestamp: 2.days.ago, exit_timestamp: 2.days.ago + 2.hours },
          { pnl: -10.0, pnl_percentage: -5.0, entry_timestamp: 3.days.ago, exit_timestamp: 3.days.ago + 30.minutes },
          { pnl: -5.0, pnl_percentage: -2.5, entry_timestamp: 4.days.ago, exit_timestamp: 4.days.ago + 45.minutes }
        ]
      end

      subject { described_class.call(trades) }

      it "computes total trades" do
        expect(subject[:total_trades]).to eq(4)
      end

      it "computes winning/losing counts" do
        expect(subject[:winning_trades]).to eq(2)
        expect(subject[:losing_trades]).to eq(2)
      end

      it "computes win rate" do
        expect(subject[:win_rate]).to eq(50.0)
      end

      it "computes total PnL" do
        expect(subject[:total_pnl]).to eq(35.0)
      end

      it "computes average win/loss" do
        expect(subject[:avg_win]).to eq(25.0)
        expect(subject[:avg_loss]).to eq(-7.5)
      end

      it "computes max win/loss" do
        expect(subject[:max_win]).to eq(30.0)
        expect(subject[:max_loss]).to eq(-10.0)
      end

      it "computes profit factor" do
        expect(subject[:profit_factor]).to eq((50.0 / 15.0).round(4))
      end

      it "computes max drawdown" do
        expect(subject[:max_drawdown]).to be >= 0
      end

      it "computes sharpe ratio" do
        expect(subject[:sharpe_ratio]).to be_a(Numeric)
      end

      it "computes expectancy" do
        expect(subject[:expectancy]).to be_a(Numeric)
      end

      it "computes average trade duration" do
        expect(subject[:avg_trade_duration]).to be > 0
      end
    end

    context "with only winning trades" do
      let(:trades) do
        [
          { pnl: 10.0, pnl_percentage: 5.0, entry_timestamp: 1.day.ago, exit_timestamp: 1.day.ago + 1.hour },
          { pnl: 20.0, pnl_percentage: 10.0, entry_timestamp: 2.days.ago, exit_timestamp: 2.days.ago + 1.hour }
        ]
      end

      it "returns infinity-like profit factor" do
        stats = described_class.call(trades)
        expect(stats[:profit_factor]).to eq(Float::INFINITY)
        expect(stats[:win_rate]).to eq(100.0)
        expect(stats[:max_drawdown]).to eq(0)
      end
    end
  end
end
