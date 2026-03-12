require 'rails_helper'

RSpec.describe TradingEngine::TechnicalIndicators::Ema do
  let(:instrument) { create(:instrument) }
  let(:context) { { indicator_cache: {} } }

  # 6 candles DESC (newest first) for period=3 (needs 3*2=6 candles)
  # Chronological order: 80, 90, 100, 110, 120, 130
  # Seed SMA = (80+90+100)/3 = 90.0
  # k = 2/(3+1) = 0.5
  # EMA after 110: 110*0.5 + 90*0.5  = 100.0
  # EMA after 120: 120*0.5 + 100*0.5 = 110.0
  # EMA after 130: 130*0.5 + 110*0.5 = 120.0
  let(:candles_desc) do
    [
      { "close" => 130.0 },
      { "close" => 120.0 },
      { "close" => 110.0 },
      { "close" => 100.0 },
      { "close" => 90.0 },
      { "close" => 80.0 }
    ]
  end
  let(:data) { { 'day' => candles_desc } }

  subject { described_class.new(instrument_id: instrument.id, data: data, context: context) }

  describe '.compute_dependency' do
    it 'registers max_offset as (period * 2) - 1' do
      deps = {}
      described_class.compute_dependency('ema', [ 'day', 9 ], deps)
      expect(deps[[ 'ema', 'day' ]]).to eq(17)
    end

    it 'tracks maximum period across multiple calls on same interval' do
      deps = {}
      described_class.compute_dependency('ema', [ 'day', 9 ], deps)
      described_class.compute_dependency('ema', [ 'day', 21 ], deps)
      expect(deps[[ 'ema', 'day' ]]).to eq(41)
    end
  end

  describe '.editor_metadata' do
    it 'returns label, snippet, and documentation' do
      meta = described_class.editor_metadata
      expect(meta[:label]).to eq('ema')
      expect(meta[:snippet]).to include('ema(')
      expect(meta[:documentation]).to be_a(String)
    end
  end

  describe '#value' do
    it 'returns the correct EMA value for period 3' do
      expect(subject.value('day', 3)).to be_within(0.0001).of(120.0)
    end

    it 'caches the result' do
      subject.value('day', 3)
      expect(context[:indicator_cache]["#{instrument.id}:ema:day:3"]).to be_within(0.0001).of(120.0)
    end

    it 'normalizes interval symbol to string' do
      expect(subject.value(:day, 3)).to be_within(0.0001).of(120.0)
    end

    it 'raises IndexError when there are insufficient candles for the warm-up period' do
      short_data = { 'day' => candles_desc.first(5) }
      indicator = described_class.new(instrument_id: instrument.id, data: short_data, context: context)
      expect { indicator.value('day', 3) }.to raise_error(IndexError)
    end

    it 'raises KeyError for a missing interval' do
      expect { subject.value('5min', 3) }.to raise_error(KeyError)
    end

    it 'raises ArgumentError for period < 1' do
      expect { subject.value('day', 0) }.to raise_error(ArgumentError)
    end

    it 'works with 5minute interval' do
      data_5m = { '5minute' => candles_desc }
      indicator = described_class.new(instrument_id: instrument.id, data: data_5m, context: context)
      expect(indicator.value('5minute', 3)).to be_within(0.0001).of(120.0)
    end

    it 'gives more weight to recent prices than SMA' do
      # EMA should be closer to 130 (recent) than the simple average of all 6
      ema_value = subject.value('day', 3)
      simple_avg = candles_desc.sum { |c| c["close"] } / 6.0  # 105.0
      expect(ema_value).to be > simple_avg
    end
  end
end
