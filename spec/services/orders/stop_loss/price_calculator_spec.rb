require "rails_helper"

RSpec.describe Orders::StopLoss::PriceCalculator do
  subject(:calculator) do
    Class.new { include Orders::StopLoss::PriceCalculator }.new
  end

  describe "#round_to_tick" do
    context "when tick_size is nil" do
      it "rounds to 2 decimal places" do
        expect(calculator.round_to_tick(100.1234, tick_size: nil, long: true)).to eq(100.12)
      end
    end

    context "when tick_size is 0" do
      it "rounds to 2 decimal places" do
        expect(calculator.round_to_tick(100.1234, tick_size: 0, long: true)).to eq(100.12)
      end
    end

    context "for long positions" do
      it "floors to the nearest tick" do
        expect(calculator.round_to_tick(99.97, tick_size: 0.05, long: true)).to eq(99.95)
      end

      it "returns exact tick boundary unchanged" do
        expect(calculator.round_to_tick(100.0, tick_size: 0.05, long: true)).to eq(100.0)
      end
    end

    context "for short positions" do
      it "ceils to the nearest tick" do
        expect(calculator.round_to_tick(100.01, tick_size: 0.05, long: false)).to eq(100.05)
      end

      it "returns exact tick boundary unchanged" do
        expect(calculator.round_to_tick(100.0, tick_size: 0.05, long: false)).to eq(100.0)
      end
    end
  end

  describe "#round_trigger_to_tick" do
    context "for long positions" do
      it "ceils to the nearest tick (most favorable = highest valid tick)" do
        expect(calculator.round_trigger_to_tick(99.97, tick_size: 0.05, long: true)).to eq(100.0)
      end

      it "returns exact tick boundary unchanged" do
        expect(calculator.round_trigger_to_tick(100.0, tick_size: 0.05, long: true)).to eq(100.0)
      end
    end

    context "for short positions" do
      it "floors to the nearest tick (most favorable = lowest valid tick)" do
        expect(calculator.round_trigger_to_tick(100.01, tick_size: 0.05, long: false)).to eq(100.0)
      end

      it "returns exact tick boundary unchanged" do
        expect(calculator.round_trigger_to_tick(100.0, tick_size: 0.05, long: false)).to eq(100.0)
      end
    end

    context "when tick_size is nil" do
      it "rounds to 2 decimal places" do
        expect(calculator.round_trigger_to_tick(100.1234, tick_size: nil, long: true)).to eq(100.12)
      end
    end
  end

  describe "#calculate_sl_limit_price" do
    context "when tick_size is nil" do
      it "applies 0.5% buffer and rounds to 2dp for long" do
        # 100 * 0.995 = 99.5
        expect(calculator.calculate_sl_limit_price(100.0, tick_size: nil, long: true)).to eq(99.5)
      end

      it "applies 0.5% buffer and rounds to 2dp for short" do
        # 100 * 1.005 = 100.5
        expect(calculator.calculate_sl_limit_price(100.0, tick_size: nil, long: false)).to eq(100.5)
      end
    end

    context "for long positions with tick_size" do
      it "floors the limit price to the nearest tick" do
        # 100 * 0.995 = 99.5, floor to nearest 0.05 => 99.5
        expect(calculator.calculate_sl_limit_price(100.0, tick_size: 0.05, long: true)).to eq(99.5)
      end
    end

    context "for short positions with tick_size" do
      it "ceils the limit price to the nearest tick" do
        # 100 * 1.005 = 100.5, ceil to nearest 0.05 => 100.5
        expect(calculator.calculate_sl_limit_price(100.0, tick_size: 0.05, long: false)).to eq(100.5)
      end
    end
  end
end
