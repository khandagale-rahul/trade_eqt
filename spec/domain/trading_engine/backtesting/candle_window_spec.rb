require "rails_helper"

RSpec.describe TradingEngine::Backtesting::CandleWindow do
  let(:five_min_candles) do
    (0..9).map do |i|
      {
        "timestamp" => Time.zone.parse("2026-03-01 09:15") + (i * 5).minutes,
        "open" => 100.0 + i,
        "high" => 105.0 + i,
        "low" => 95.0 + i,
        "close" => 101.0 + i
      }
    end
  end

  let(:day_candles) do
    [
      { "timestamp" => Time.zone.parse("2026-02-27 00:00"), "open" => 90.0, "high" => 95.0, "low" => 85.0, "close" => 92.0 },
      { "timestamp" => Time.zone.parse("2026-02-28 00:00"), "open" => 92.0, "high" => 98.0, "low" => 90.0, "close" => 96.0 },
      { "timestamp" => Time.zone.parse("2026-03-01 00:00"), "open" => 96.0, "high" => 100.0, "low" => 93.0, "close" => 98.0 }
    ]
  end

  let(:dependencies) { { [ "close", "5minute" ] => 2, [ "close", "day" ] => 1 } }

  subject do
    described_class.new(
      candles_by_interval: { "5minute" => five_min_candles, "day" => day_candles },
      dependencies: dependencies
    )
  end

  describe "#data_at" do
    it "returns candles in descending order (index 0 = current)" do
      data = subject.data_at("5minute", 3)
      expect(data["5minute"].first["close"]).to eq(five_min_candles[3]["close"])
      expect(data["5minute"].size).to be <= 4 # step_index + 1 or fewer
    end

    it "returns day candles aligned by timestamp" do
      data = subject.data_at("5minute", 5)
      expect(data["day"]).to be_present
      # Day candles should be desc order, most recent first
      expect(data["day"].first["timestamp"]).to be <= five_min_candles[5]["timestamp"]
    end

    it "handles step 0" do
      data = subject.data_at("5minute", 0)
      expect(data["5minute"].size).to eq(1)
      expect(data["5minute"].first["close"]).to eq(five_min_candles[0]["close"])
    end
  end

  describe "#iteration_size" do
    it "returns count of candles for the interval" do
      expect(subject.iteration_size("5minute")).to eq(10)
      expect(subject.iteration_size("day")).to eq(3)
    end

    it "returns 0 for missing interval" do
      expect(subject.iteration_size("15minute")).to eq(0)
    end
  end

  describe "#min_start_step" do
    it "returns the max offset needed for the iteration interval" do
      # dependencies has ["close", "5minute"] => 2, so at least 2 prior candles needed
      expect(subject.min_start_step("5minute")).to eq(2)
    end

    it "returns 0 for an interval that has no offset requirement in dependencies" do
      expect(subject.min_start_step("15minute")).to eq(0)
    end
  end

  describe "#candle_at_step" do
    it "returns the candle at given index" do
      candle = subject.candle_at_step("5minute", 3)
      expect(candle["close"]).to eq(five_min_candles[3]["close"])
    end

    it "returns nil for out-of-bounds index" do
      expect(subject.candle_at_step("5minute", 99)).to be_nil
    end
  end
end
