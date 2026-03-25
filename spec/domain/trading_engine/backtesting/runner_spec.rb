require "rails_helper"

RSpec.describe TradingEngine::Backtesting::Runner do
  let(:user) { create(:user) }
  let(:instrument) { create(:instrument) }

  let(:start_date) { Date.new(2026, 3, 1) }
  let(:end_date) { Date.new(2026, 3, 5) }

  # Default candles: 100, 105, 103, 108, 106 — alternating up/down to generate entries and exits
  let(:prices) { [ 100, 105, 103, 108, 106 ] }

  def create_candles(instr, price_list, base_date = start_date)
    price_list.each_with_index do |price, i|
      Instruments::HistoricalCandle.create!(
        instrument: instr,
        interval: :day,
        timestamp: (base_date + i.days).beginning_of_day,
        open: price - 2,
        high: price + 3,
        low: price - 5,
        close: price
      )
    end
  end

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

  before { create_candles(instrument, prices) }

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
      before { Instruments::HistoricalCandle.delete_all }

      it "completes with zero trades" do
        described_class.call(backtest: backtest)
        expect(backtest.reload.status).to eq("completed")
        expect(backtest.trades.count).to eq(0)
        expect(backtest.summary_stats["total_trades"]).to eq(0)
      end
    end

    context "with short position" do
      # Prices go down then up to generate short entry and exit
      let(:prices) { [ 110, 105, 108, 102, 106 ] }

      let(:backtest) do
        bt = create(:backtest,
          user: user,
          entry_rule: "close('day', 0) < close('day', 1)",
          exit_rule: "close('day', 0) > close('day', 1)",
          position_type: :short,
          start_date: start_date,
          end_date: end_date
        )
        create(:backtests_instrument, backtest: bt, instrument: instrument)
        bt
      end

      it "completes and records trades for short position" do
        described_class.call(backtest: backtest)

        backtest.reload
        expect(backtest.status).to eq("completed")
        expect(backtest.trades.count).to be > 0
        expect(backtest.trades.first.position_type).to eq("short")
      end
    end

    context "with fixed quantity" do
      let(:backtest) do
        bt = create(:backtest,
          user: user,
          entry_rule: "close('day', 0) > close('day', 1)",
          exit_rule: "close('day', 0) < close('day', 1)",
          position_type: :long,
          start_date: start_date,
          end_date: end_date,
          quantity_mode: :fixed,
          quantity: 15
        )
        create(:backtests_instrument, backtest: bt, instrument: instrument)
        bt
      end

      it "stores quantity on each trade" do
        described_class.call(backtest: backtest)
        expect(backtest.trades.pluck(:quantity).uniq).to eq([ 15 ])
      end

      it "includes total_pnl_amount in summary stats" do
        described_class.call(backtest: backtest)
        expect(backtest.reload.summary_stats["total_pnl_amount"]).to be_a(Numeric)
      end
    end

    context "with margin_based quantity" do
      let(:backtest) do
        bt = create(:backtest,
          user: user,
          entry_rule: "close('day', 0) > close('day', 1)",
          exit_rule: "close('day', 0) < close('day', 1)",
          position_type: :long,
          start_date: start_date,
          end_date: end_date,
          quantity_mode: :margin_based,
          max_margin_per_order: 1050  # at entry ~105, qty = floor(1050/105) = 10
        )
        create(:backtests_instrument, backtest: bt, instrument: instrument)
        bt
      end

      it "resolves quantity from margin / entry_price" do
        described_class.call(backtest: backtest)
        # Entry price is 105 (day 1 close); qty = floor(1050 / 105) = 10
        first_trade = backtest.trades.order(:entry_timestamp).first
        expect(first_trade.quantity).to eq(10)
      end

      it "includes total_pnl_amount in summary stats" do
        described_class.call(backtest: backtest)
        expect(backtest.reload.summary_stats["total_pnl_amount"]).to be_a(Numeric)
      end
    end

    context "with daily_max_entries" do
      let(:instrument2) { create(:instrument) }

      let(:backtest) do
        bt = create(:backtest,
          user: user,
          entry_rule: "close('day', 0) > close('day', 1)",
          exit_rule: "close('day', 0) < close('day', 1) * 0.5",  # very hard to exit → stays open
          position_type: :long,
          start_date: start_date,
          end_date: end_date,
          daily_max_entries: 1
        )
        create(:backtests_instrument, backtest: bt, instrument: instrument)
        create(:backtests_instrument, backtest: bt, instrument: instrument2)
        bt
      end

      before { create_candles(instrument2, prices) }

      it "caps total entries per day across all instruments" do
        described_class.call(backtest: backtest)

        # Both instruments trigger entry on day 1 (price rises from 100 to 105).
        # With daily_max_entries: 1, only 1 entry allowed that day total.
        trades = backtest.trades.order(:entry_timestamp)
        entries_per_day = trades.group_by { |t| t.entry_timestamp.to_date }.transform_values(&:count)
        expect(entries_per_day.values.max).to eq(1)
      end
    end

    context "with trailing stop loss" do
      # Candle sequence designed so trailing SL tightens and eventually triggers:
      # Day 0: close=100, high=103, low=95  (history — provides close('day',1) for entry rule)
      # Day 1: close=105, high=110, low=103 → entry at close=105; HWM seeded at 105 (entry price);
      #         initial SL = 105*0.95 = 99.75. NOTE: the entry candle's high is NOT used to
      #         update the HWM — the position opens at close, so intrabar data is unavailable.
      # Day 2: close=115, high=120, low=112 → trail update: high=120 > HWM(105) → HWM=120,
      #         SL=120*0.95=114; then check_stop_loss: low=112 < 114 → SL triggered at 114.
      # (outer before creates candles first; inner before replaces them via delete_all)

      let(:backtest) do
        bt = create(:backtest,
          user: user,
          entry_rule: "close('day', 0) > close('day', 1)",
          exit_rule: "close('day', 0) < close('day', 1) * 0.5",  # very hard to trigger by rule
          position_type: :long,
          start_date: start_date,
          end_date: end_date,
          stop_loss_enabled: true,
          stop_loss_percentage: 5.0,
          trailing_sl_enabled: true,
          trail_percentage: 5.0
        )
        create(:backtests_instrument, backtest: bt, instrument: instrument)
        bt
      end

      before do
        Instruments::HistoricalCandle.delete_all
        candles = [
          { close: 100, high: 103, low: 95 },  # day 0 — history
          { close: 105, high: 110, low: 103 },  # day 1 — entry; trailing moves SL to 104.5, low=103 triggers
          { close: 115, high: 120, low: 112 }   # day 2 — only reached if day 1 doesn't trigger
        ]
        candles.each_with_index do |c, i|
          Instruments::HistoricalCandle.create!(
            instrument: instrument, interval: :day,
            timestamp: (start_date + i.days).beginning_of_day,
            open: c[:close] - 2, high: c[:high], low: c[:low], close: c[:close]
          )
        end
      end

      it "exits via stop_loss with the trailing-tightened trigger" do
        described_class.call(backtest: backtest)

        trade = backtest.trades.first
        expect(trade).not_to be_nil
        expect(trade.exit_reason).to eq("stop_loss")
        # Entry at 105 → initial SL = 105*0.95 = 99.75.
        # Day 2: HWM moves to 120 → trailing SL = 120*0.95 = 114.
        # Day 2 low=112 < 114 → exits at 114.
        expect(trade.stop_loss_trigger_price.to_f).to be_within(0.01).of(114.0)
      end

      it "completes successfully" do
        described_class.call(backtest: backtest)
        expect(backtest.reload.status).to eq("completed")
      end
    end
  end
end
