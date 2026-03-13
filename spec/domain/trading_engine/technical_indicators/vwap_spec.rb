require "rails_helper"

RSpec.describe TradingEngine::TechnicalIndicators::Vwap do
  let(:instrument) { create(:instrument) }
  let(:context)    { { indicator_cache: {} } }

  # typical_price = (H + L + C) / 3
  # candle_0 (most recent): tp = (110+90+105)/3 = 101.6667, vol = 200
  # candle_1:               tp = (108+88+100)/3 = 98.6667,  vol = 100
  # VWAP = (101.6667*200 + 98.6667*100) / (200+100)
  #       = (20333.33 + 9866.67) / 300 = 30200 / 300 ≈ 100.6667
  let(:candle_0) { { "high" => 110.0, "low" => 90.0,  "close" => 105.0, "volume" => 200 } }
  let(:candle_1) { { "high" => 108.0, "low" => 88.0,  "close" => 100.0, "volume" => 100 } }
  let(:data)     { { "day" => [ candle_0, candle_1 ] } }

  subject { described_class.new(instrument_id: instrument.id, data: data, context: context) }

  describe ".compute_dependency" do
    it "sets max_offset to 74 for 5minute" do
      deps = {}
      described_class.compute_dependency("vwap", [ "5minute" ], deps)
      expect(deps[[ "vwap", "5minute" ]]).to eq(74)
    end

    it "sets max_offset to 24 for 15minute" do
      deps = {}
      described_class.compute_dependency("vwap", [ "15minute" ], deps)
      expect(deps[[ "vwap", "15minute" ]]).to eq(24)
    end

    it "sets max_offset to 1 for day" do
      deps = {}
      described_class.compute_dependency("vwap", [ "day" ], deps)
      expect(deps[[ "vwap", "day" ]]).to eq(1)
    end

    it "tracks maximum across multiple calls on same interval" do
      deps = {}
      described_class.compute_dependency("vwap", [ "5minute" ], deps)
      described_class.compute_dependency("vwap", [ "5minute" ], deps)
      expect(deps[[ "vwap", "5minute" ]]).to eq(74)
    end
  end

  describe ".editor_metadata" do
    it "returns label, snippet, and documentation" do
      meta = described_class.editor_metadata
      expect(meta[:label]).to eq("vwap")
      expect(meta[:snippet]).to include("vwap(")
      expect(meta[:documentation]).to be_a(String)
    end
  end

  describe "#value" do
    it "returns the correct VWAP" do
      # (101.6667*200 + 98.6667*100) / 300 ≈ 100.6667
      expected = ((110.0 + 90.0 + 105.0) / 3.0 * 200 + (108.0 + 88.0 + 100.0) / 3.0 * 100) / 300.0
      expect(subject.value("day")).to be_within(0.0001).of(expected)
    end

    it "equals the typical price when there is only one candle" do
      single = { "day" => [ { "high" => 120.0, "low" => 80.0, "close" => 100.0, "volume" => 500 } ] }
      indicator = described_class.new(instrument_id: instrument.id, data: single, context: context)
      expect(indicator.value("day")).to be_within(0.0001).of((120.0 + 80.0 + 100.0) / 3.0)
    end

    it "caches the result" do
      subject.value("day")
      cached = context[:indicator_cache]["#{instrument.id}:vwap:day"]
      expect(cached).to be_a(Float)
    end

    it "normalizes interval symbol to string" do
      expect(subject.value(:day)).to be_within(0.0001).of(subject.value("day"))
    end

    it "raises KeyError for a missing interval" do
      expect { subject.value("5minute") }.to raise_error(KeyError)
    end

    it "raises ArgumentError when total volume is zero" do
      zero_vol = { "day" => [ { "high" => 110.0, "low" => 90.0, "close" => 100.0, "volume" => 0 } ] }
      indicator = described_class.new(instrument_id: instrument.id, data: zero_vol, context: context)
      expect { indicator.value("day") }.to raise_error(ArgumentError, /volume is zero/)
    end

    it "works with 5minute interval" do
      data_5m = { "5minute" => [ candle_0, candle_1 ] }
      indicator = described_class.new(instrument_id: instrument.id, data: data_5m, context: context)
      expect(indicator.value("5minute")).to be_a(Float)
    end
  end
end
