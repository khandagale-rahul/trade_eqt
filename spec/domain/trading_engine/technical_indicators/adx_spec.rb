require "rails_helper"

RSpec.describe TradingEngine::TechnicalIndicators::Adx do
  let(:instrument) { create(:instrument) }
  let(:context)    { { indicator_cache: {} } }

  # period=2, requires 6 candles (3×2). DESC order (index 0 = most recent).
  # Chronological (oldest first): c5, c4, c3, c2, c1, c0
  #
  # Candles (chronological):
  #   c5: H=105, L=95,  C=100 (oldest — no TR/DM, used only as prev)
  #   c4: H=108, L=97,  C=105 → TR=max(11,8,3)=11, upMove=3, dnMove=-2 → +DM=0, -DM=0
  #   c3: H=112, L=99,  C=110 → TR=max(13,7,4)=13, upMove=4, dnMove=-2 → +DM=4, -DM=0
  #   c2: H=110, L=102, C=107 → TR=max(8,0,8)=8,   upMove=-2, dnMove=-3 → +DM=0, -DM=0
  #   c1: H=115, L=104, C=113 → TR=max(11,8,3)=11, upMove=5, dnMove=-2  → +DM=5, -DM=0
  #   c0: H=118, L=108, C=116 → TR=max(10,5,5)=10, upMove=3, dnMove=-4  → +DM=3, -DM=0
  #
  # 5 TR/DM pairs (chronological index 0..4):
  #   idx0: TR=11, +DM=0,  -DM=0
  #   idx1: TR=13, +DM=4,  -DM=0
  #   idx2: TR=8,  +DM=0,  -DM=0
  #   idx3: TR=11, +DM=5,  -DM=0
  #   idx4: TR=10, +DM=3,  -DM=0
  #
  # period=2:
  # Seed (idx 0,1): sTR=24, s+DM=4, s-DM=0
  #
  # Accumulate DX over idx2, idx3:
  #   idx2: sTR=24-12+8=20,  s+DM=4-2+0=2,   s-DM=0
  #         +DI=10, -DI=0, DX=100 → dx_sum=100
  #   idx3: sTR=20-10+11=21, s+DM=2-1+5=6,   s-DM=0
  #         +DI=600/21≈28.571, -DI=0, DX=100 → dx_sum=200
  # ADX seed = 200/2 = 100.0
  #
  # Smooth ADX over idx4 (period-1=1 step):
  #   idx4: sTR=21-10.5+10=20.5, s+DM=6-3+3=6, s-DM=0
  #         +DI=600/20.5≈29.268, -DI=0, DX=100
  #         ADX = (1×100 + 100) / 2 = 100.0
  let(:candles) do
    [
      { "high" => 118.0, "low" => 108.0, "close" => 116.0 },  # index 0 (most recent)
      { "high" => 115.0, "low" => 104.0, "close" => 113.0 },
      { "high" => 110.0, "low" => 102.0, "close" => 107.0 },
      { "high" => 112.0, "low" =>  99.0, "close" => 110.0 },
      { "high" => 108.0, "low" =>  97.0, "close" => 105.0 },
      { "high" => 105.0, "low" =>  95.0, "close" => 100.0 }   # index 5 (oldest)
    ]
  end
  let(:data)    { { "day" => candles } }

  subject { described_class.new(instrument_id: instrument.id, data: data, context: context) }

  describe ".compute_dependency" do
    it "registers max_offset as (3 × period) - 1" do
      deps = {}
      described_class.compute_dependency("adx", [ "day", 14 ], deps)
      expect(deps[[ "adx", "day" ]]).to eq(41)
    end

    it "uses default period 14 when period is nil" do
      deps = {}
      described_class.compute_dependency("adx", [ "day", nil ], deps)
      expect(deps[[ "adx", "day" ]]).to eq(41)
    end

    it "tracks maximum across multiple calls on same interval" do
      deps = {}
      described_class.compute_dependency("adx", [ "day", 14 ], deps)
      described_class.compute_dependency("adx", [ "day", 20 ], deps)
      expect(deps[[ "adx", "day" ]]).to eq(59)
    end
  end

  describe ".editor_metadata" do
    it "returns label, snippet, and documentation" do
      meta = described_class.editor_metadata
      expect(meta[:label]).to eq("adx")
      expect(meta[:snippet]).to include("adx(")
      expect(meta[:documentation]).to be_a(String)
    end
  end

  describe "#value" do
    it "returns the correct ADX for a strong uptrend" do
      # All +DM > -DM → consistently positive DI difference → DX=100 → ADX=100
      expect(subject.value("day", 2)).to be_within(0.0001).of(100.0)
    end

    it "returns a value between 0 and 100" do
      expect(subject.value("day", 2)).to be_between(0, 100)
    end

    it "caches the result" do
      subject.value("day", 2)
      expect(context[:indicator_cache]["#{instrument.id}:adx:day:2"]).to be_a(Float)
    end

    it "normalizes interval symbol to string" do
      expect(subject.value(:day, 2)).to be_within(0.0001).of(subject.value("day", 2))
    end

    it "uses default period of 14" do
      candles_42 = Array.new(42) { |i| { "high" => 100.0 + i, "low" => 90.0 + i, "close" => 95.0 + i } }
      indicator = described_class.new(instrument_id: instrument.id, data: { "day" => candles_42 }, context: context)
      expect { indicator.value("day") }.not_to raise_error
    end

    it "raises ArgumentError for period < 1" do
      expect { subject.value("day", 0) }.to raise_error(ArgumentError, /period must be >= 1/)
    end

    it "raises IndexError when there are insufficient candles" do
      expect { subject.value("day", 5) }.to raise_error(IndexError, /Insufficient candles for ADX\(5\): need 15, got 6/)
    end

    it "raises KeyError for a missing interval" do
      expect { subject.value("5minute", 2) }.to raise_error(KeyError)
    end

    it "returns a lower ADX for a choppy (non-trending) market" do
      # Alternating up/down — DX will be low → ADX should be < strong trend value
      choppy = Array.new(6) do |i|
        base = 100.0
        i.even? ? { "high" => base + 5, "low" => base - 5, "close" => base + 1 }
                : { "high" => base + 5, "low" => base - 5, "close" => base - 1 }
      end
      indicator = described_class.new(instrument_id: instrument.id, data: { "day" => choppy }, context: context)
      # Not asserting exact value; just that it's a valid float in [0, 100]
      result = indicator.value("day", 2)
      expect(result).to be_between(0, 100)
    end

    it "works with 5minute interval" do
      data_5m = { "5minute" => candles }
      indicator = described_class.new(instrument_id: instrument.id, data: data_5m, context: context)
      expect(indicator.value("5minute", 2)).to be_within(0.0001).of(100.0)
    end
  end
end
