require "rails_helper"

RSpec.describe TradingEngine::Backtesting::PositionTracker do
  describe "long position" do
    subject { described_class.new(position_type: :long, stop_loss_enabled: true, stop_loss_percentage: 2.0) }

    it "starts idle" do
      expect(subject).to be_idle
      expect(subject).not_to be_open
    end

    it "opens a position" do
      subject.open_position(price: 100.0, timestamp: Time.current)
      expect(subject).to be_open
      expect(subject.entry_price).to eq(100.0)
      expect(subject.stop_loss_trigger_price).to eq(98.0)
    end

    it "raises when opening while already open" do
      subject.open_position(price: 100.0, timestamp: Time.current)
      expect { subject.open_position(price: 110.0, timestamp: Time.current) }.to raise_error("Position already open")
    end

    it "closes a position with profit" do
      subject.open_position(price: 100.0, timestamp: 1.hour.ago)
      trade = subject.close_position(price: 110.0, timestamp: Time.current, reason: :rule)

      expect(subject).to be_idle
      expect(trade[:pnl]).to eq(10.0)
      expect(trade[:pnl_percentage]).to eq(10.0)
      expect(trade[:exit_reason]).to eq(:rule)
    end

    it "closes a position with loss" do
      subject.open_position(price: 100.0, timestamp: 1.hour.ago)
      trade = subject.close_position(price: 95.0, timestamp: Time.current, reason: :stop_loss)

      expect(trade[:pnl]).to eq(-5.0)
      expect(trade[:pnl_percentage]).to eq(-5.0)
    end

    it "detects stop loss trigger on low" do
      subject.open_position(price: 100.0, timestamp: Time.current)
      candle = { "low" => 97.0, "high" => 102.0 }
      expect(subject.check_stop_loss(candle)).to eq(98.0)
    end

    it "does not trigger stop loss when low is above trigger" do
      subject.open_position(price: 100.0, timestamp: Time.current)
      candle = { "low" => 99.0, "high" => 105.0 }
      expect(subject.check_stop_loss(candle)).to be_nil
    end

    it "resets to idle after close" do
      subject.open_position(price: 100.0, timestamp: 1.hour.ago)
      subject.close_position(price: 110.0, timestamp: Time.current, reason: :rule)
      expect(subject).to be_idle
      expect(subject.stop_loss_trigger_price).to be_nil
    end
  end

  describe "quantity" do
    subject { described_class.new(position_type: :long, stop_loss_enabled: false) }

    it "stores quantity in trade dict" do
      subject.open_position(price: 100.0, timestamp: Time.current, quantity: 25)
      trade = subject.close_position(price: 110.0, timestamp: Time.current, reason: :rule)
      expect(trade[:quantity]).to eq(25)
    end

    it "stores nil quantity when not provided" do
      subject.open_position(price: 100.0, timestamp: Time.current)
      trade = subject.close_position(price: 110.0, timestamp: Time.current, reason: :rule)
      expect(trade[:quantity]).to be_nil
    end
  end

  describe "short position" do
    subject { described_class.new(position_type: :short, stop_loss_enabled: true, stop_loss_percentage: 2.0) }

    it "computes correct SL trigger for short" do
      subject.open_position(price: 100.0, timestamp: Time.current)
      expect(subject.stop_loss_trigger_price).to eq(102.0)
    end

    it "computes PnL correctly for short" do
      subject.open_position(price: 100.0, timestamp: 1.hour.ago)
      trade = subject.close_position(price: 95.0, timestamp: Time.current, reason: :rule)
      expect(trade[:pnl]).to eq(5.0)
    end

    it "detects stop loss trigger on high for short" do
      subject.open_position(price: 100.0, timestamp: Time.current)
      candle = { "low" => 95.0, "high" => 103.0 }
      expect(subject.check_stop_loss(candle)).to eq(102.0)
    end
  end

  describe "without stop loss" do
    subject { described_class.new(position_type: :long, stop_loss_enabled: false) }

    it "does not trigger stop loss" do
      subject.open_position(price: 100.0, timestamp: Time.current)
      candle = { "low" => 50.0, "high" => 150.0 }
      expect(subject.check_stop_loss(candle)).to be_nil
    end

    it "has nil stop_loss_trigger_price" do
      subject.open_position(price: 100.0, timestamp: Time.current)
      expect(subject.stop_loss_trigger_price).to be_nil
    end
  end

  describe "trailing SL — long position" do
    subject do
      described_class.new(
        position_type: :long,
        stop_loss_enabled: true,
        stop_loss_percentage: 5.0,
        trailing_sl_enabled: true,
        trail_percentage: 5.0
      )
    end

    before { subject.open_position(price: 100.0, timestamp: Time.current) }

    it "initializes HWM at entry price" do
      # Initial SL: 100 * 0.95 = 95
      expect(subject.stop_loss_trigger_price).to eq(95.0)
    end

    it "tightens SL when price moves up" do
      candle = { "high" => 120.0, "low" => 118.0 }
      subject.update_trailing_sl(candle)
      # New SL: 120 * 0.95 = 114.0 (tighter than original 95)
      expect(subject.stop_loss_trigger_price).to be_within(0.01).of(114.0)
    end

    it "does not loosen SL when price drops" do
      candle_up   = { "high" => 120.0, "low" => 118.0 }
      candle_down = { "high" => 105.0, "low" => 100.0 }
      subject.update_trailing_sl(candle_up)
      trigger_after_rise = subject.stop_loss_trigger_price
      subject.update_trailing_sl(candle_down)
      expect(subject.stop_loss_trigger_price).to eq(trigger_after_rise)
    end

    it "triggers SL at the new tighter price after HWM rises" do
      subject.update_trailing_sl("high" => 120.0, "low" => 116.0)
      # New SL = 120 * 0.95 = 114; candle with low=113 should trigger
      candle = { "high" => 115.0, "low" => 113.0 }
      subject.update_trailing_sl(candle)
      sl_price = subject.check_stop_loss({ "high" => 115.0, "low" => 113.0 })
      expect(sl_price).not_to be_nil
    end

    it "does not update HWM when trail_step_percentage is not met" do
      subject_with_step = described_class.new(
        position_type: :long,
        stop_loss_enabled: true,
        stop_loss_percentage: 5.0,
        trailing_sl_enabled: true,
        trail_percentage: 5.0,
        trail_step_percentage: 2.0
      )
      subject_with_step.open_position(price: 100.0, timestamp: Time.current)
      original_trigger = subject_with_step.stop_loss_trigger_price

      # High of 101 does not meet 2% step (need > 100 * 1.02 = 102)
      subject_with_step.update_trailing_sl("high" => 101.0, "low" => 99.0)
      expect(subject_with_step.stop_loss_trigger_price).to eq(original_trigger)
    end

    it "does nothing when idle" do
      tracker = described_class.new(
        position_type: :long, stop_loss_enabled: true,
        stop_loss_percentage: 5.0, trailing_sl_enabled: true, trail_percentage: 5.0
      )
      expect { tracker.update_trailing_sl("high" => 200.0, "low" => 190.0) }.not_to raise_error
    end
  end

  describe "trailing SL — short position" do
    subject do
      described_class.new(
        position_type: :short,
        stop_loss_enabled: true,
        stop_loss_percentage: 5.0,
        trailing_sl_enabled: true,
        trail_percentage: 5.0
      )
    end

    before { subject.open_position(price: 100.0, timestamp: Time.current) }

    it "tightens SL when price moves down" do
      candle = { "high" => 95.0, "low" => 80.0 }
      subject.update_trailing_sl(candle)
      # New SL: 80 * 1.05 = 84 (tighter than original 105)
      expect(subject.stop_loss_trigger_price).to be_within(0.01).of(84.0)
    end

    it "does not loosen SL when price rises" do
      candle_down = { "high" => 95.0, "low" => 80.0 }
      candle_up   = { "high" => 98.0, "low" => 96.0 }
      subject.update_trailing_sl(candle_down)
      trigger_after_drop = subject.stop_loss_trigger_price
      subject.update_trailing_sl(candle_up)
      expect(subject.stop_loss_trigger_price).to eq(trigger_after_drop)
    end
  end
end
