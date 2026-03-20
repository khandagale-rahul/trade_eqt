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
end
