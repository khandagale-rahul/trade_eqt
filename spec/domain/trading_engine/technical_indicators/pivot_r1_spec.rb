require "rails_helper"

RSpec.describe TradingEngine::TechnicalIndicators::PivotR1 do
  let(:instrument) { create(:instrument) }
  let(:context)    { { indicator_cache: {} } }

  # prev candle (offset 1): H=120, L=80, C=100
  # Pivot = (120 + 80 + 100) / 3 = 100.0
  # R1 = 2×100 − 80 = 120.0
  let(:candle_0) { { "high" => 115.0, "low" => 95.0, "close" => 108.0 } }
  let(:candle_1) { { "high" => 120.0, "low" => 80.0, "close" => 100.0 } }
  let(:data)     { { "day" => [ candle_0, candle_1 ] } }

  subject { described_class.new(instrument_id: instrument.id, data: data, context: context) }

  describe ".compute_dependency" do
    it "sets max_offset to 1 (needs 2 candles)" do
      deps = {}
      described_class.compute_dependency("pivot_r1", [ "day" ], deps)
      expect(deps[[ "pivot_r1", "day" ]]).to eq(1)
    end

    it "returns nil for missing interval parameter" do
      deps = {}
      expect(described_class.compute_dependency("pivot_r1", [ nil ], deps)).to be_nil
    end
  end

  describe ".editor_metadata" do
    it "returns label, snippet, and documentation" do
      meta = described_class.editor_metadata
      expect(meta[:label]).to eq("pivot_r1")
      expect(meta[:snippet]).to include("pivot_r1(")
      expect(meta[:documentation]).to be_a(String)
    end
  end

  describe "#value" do
    it "returns 2×Pivot − Low of the previous candle" do
      expect(subject.value("day")).to eq(120.0)
    end

    it "is always >= pivot" do
      pivot    = (120.0 + 80.0 + 100.0) / 3.0
      expect(subject.value("day")).to be >= pivot
    end

    it "caches the result" do
      subject.value("day")
      expect(context[:indicator_cache]["#{instrument.id}:pivot_r1:day"]).to eq(120.0)
    end

    it "normalizes interval symbol to string" do
      expect(subject.value(:day)).to eq(subject.value("day"))
    end

    it "raises KeyError for a missing interval" do
      expect { subject.value("5minute") }.to raise_error(KeyError)
    end

    it "raises IndexError when there is no previous candle" do
      single = { "day" => [ candle_0 ] }
      indicator = described_class.new(instrument_id: instrument.id, data: single, context: context)
      expect { indicator.value("day") }.to raise_error(IndexError)
    end

    it "works with 5minute interval" do
      data_5m = { "5minute" => [ candle_0, candle_1 ] }
      indicator = described_class.new(instrument_id: instrument.id, data: data_5m, context: context)
      expect(indicator.value("5minute")).to eq(120.0)
    end
  end
end
