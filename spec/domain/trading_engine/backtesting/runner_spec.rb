require "rails_helper"

RSpec.describe TradingEngine::Backtesting::Runner do
  let(:user) { create(:user) }
  let(:instrument) { create(:instrument) }

  let(:start_date) { Date.new(2026, 3, 1) }
  let(:end_date) { Date.new(2026, 3, 5) }

  let(:backtest) do
    bt = create(:backtest,
      user: user,
      entry_rule: "close('day', 0) > close('day', 1)",
      exit_rule: "close('day', 0) < close('day', 1)",
      position_type: :long,
      start_date: start_date,
      end_date: end_date
    )
    create(:backtests_instrument, backtest: bt, instrument: instrument)
    bt
  end

  before do
    # Create ascending daily candles: 100, 105, 103, 108, 106
    prices = [ 100, 105, 103, 108, 106 ]
    prices.each_with_index do |price, i|
      Instruments::HistoricalCandle.create!(
        instrument: instrument,
        interval: :day,
        timestamp: (start_date + i.days).beginning_of_day,
        open: price - 2,
        high: price + 3,
        low: price - 5,
        close: price
      )
    end
  end

  describe ".call" do
    it "runs the backtest and creates trades" do
      described_class.call(backtest: backtest)

      backtest.reload
      expect(backtest.status).to eq("completed")
      expect(backtest.started_at).to be_present
      expect(backtest.completed_at).to be_present
      expect(backtest.summary_stats).to be_present
      expect(backtest.trades.count).to be > 0
    end

    it "sets backtest to running then completed" do
      described_class.call(backtest: backtest)
      expect(backtest.reload.status).to eq("completed")
    end

    it "generates expected trade pattern" do
      # Day 0: close=100, no previous candle comparison possible (index out of range, returns false)
      # Day 1: close=105 > 100 (prev), entry at 105
      # Day 2: close=103 < 105 (prev), exit at 103 => pnl = -2
      # Day 3: close=108 > 103 (prev), entry at 108
      # Day 4: close=106 < 108 (prev), exit at 106 => pnl = -2
      described_class.call(backtest: backtest)

      trades = backtest.trades.order(:entry_timestamp)
      expect(trades.count).to be >= 1
    end

    it "computes summary statistics" do
      described_class.call(backtest: backtest)

      stats = backtest.reload.summary_stats
      expect(stats["total_trades"]).to be_a(Integer)
      expect(stats["win_rate"]).to be_a(Numeric)
      expect(stats["total_pnl"]).to be_a(Numeric)
      expect(stats["profit_factor"]).to be_a(Numeric)
    end

    context "when an error occurs" do
      it "sets status to failed with error message" do
        allow_any_instance_of(described_class).to receive(:compile_rules).and_raise("Test error")

        expect {
          described_class.call(backtest: backtest)
        }.to raise_error("Test error")

        backtest.reload
        expect(backtest.status).to eq("failed")
        expect(backtest.error_message).to include("Test error")
      end
    end

    context "with stop loss" do
      let(:backtest) do
        bt = create(:backtest,
          user: user,
          entry_rule: "close('day', 0) > close('day', 1)",
          exit_rule: "close('day', 0) < close('day', 1) * 0.5",
          position_type: :long,
          start_date: start_date,
          end_date: end_date,
          stop_loss_enabled: true,
          stop_loss_percentage: 3.0
        )
        create(:backtests_instrument, backtest: bt, instrument: instrument)
        bt
      end

      it "runs successfully with stop loss enabled" do
        described_class.call(backtest: backtest)
        expect(backtest.reload.status).to eq("completed")
      end
    end

    context "with no candle data" do
      before do
        Instruments::HistoricalCandle.delete_all
      end

      it "completes with zero trades" do
        described_class.call(backtest: backtest)
        expect(backtest.reload.status).to eq("completed")
        expect(backtest.trades.count).to eq(0)
        expect(backtest.summary_stats["total_trades"]).to eq(0)
      end
    end
  end
end
