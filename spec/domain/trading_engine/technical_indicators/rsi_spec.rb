require 'rails_helper'

RSpec.describe TradingEngine::TechnicalIndicators::Rsi do
  let(:instrument) { create(:instrument) }
  let(:context) { { indicator_cache: {} } }

  # period=2, needs 4 candles (period * 2)
  # Candles DESC: 105, 100, 110, 95
  # Chronological: 95, 110, 100, 105
  # Deltas: +15, -10, +5
  # Seed (first 2 deltas): avg_gain = 15/2 = 7.5, avg_loss = 10/2 = 5.0
  # Smooth (last 1 delta: +5): avg_gain = (7.5*1 + 5) / 2 = 6.25, avg_loss = (5.0*1 + 0) / 2 = 2.5
  # RS = 6.25 / 2.5 = 2.5
  # RSI = 100 - (100 / (1 + 2.5)) = 100 - 28.5714... = 71.4285...
  let(:candles_desc) do
    [
      { "close" => 105.0 },
      { "close" => 100.0 },
      { "close" => 110.0 },
      { "close" => 95.0 }
    ]
  end
  let(:data) { { 'day' => candles_desc } }

  subject { described_class.new(instrument_id: instrument.id, data: data, context: context) }

  describe '.compute_dependency' do
    it 'registers max_offset as (period * 2) - 1' do
      deps = {}
      described_class.compute_dependency('rsi', [ 'day', 14 ], deps)
      expect(deps[[ 'rsi', 'day' ]]).to eq(27)
    end

    it 'tracks maximum period across multiple calls on same interval' do
      deps = {}
      described_class.compute_dependency('rsi', [ 'day', 9 ], deps)
      described_class.compute_dependency('rsi', [ 'day', 14 ], deps)
      expect(deps[[ 'rsi', 'day' ]]).to eq(27)
    end
  end

  describe '.editor_metadata' do
    it 'returns label, snippet, and documentation' do
      meta = described_class.editor_metadata
      expect(meta[:label]).to eq('rsi')
      expect(meta[:snippet]).to include('rsi(')
      expect(meta[:documentation]).to be_a(String)
    end
  end

  describe '#value' do
    it 'returns the correct RSI for known inputs' do
      expect(subject.value('day', 2)).to be_within(0.0001).of(71.4286)
    end

    it 'returns 100.0 when all deltas are gains (avg_loss = 0)' do
      # DESC: 140, 130, 120, 110 → Chrono: 110, 120, 130, 140 → deltas: +10, +10, +10
      all_up = [ { "close" => 140.0 }, { "close" => 130.0 }, { "close" => 120.0 }, { "close" => 110.0 } ]
      indicator = described_class.new(instrument_id: instrument.id, data: { 'day' => all_up }, context: context)
      expect(indicator.value('day', 2)).to eq(100.0)
    end

    it 'returns 0.0 when all deltas are losses (avg_gain = 0)' do
      # DESC: 80, 90, 100, 110 → Chrono: 110, 100, 90, 80 → deltas: -10, -10, -10
      all_down = [ { "close" => 80.0 }, { "close" => 90.0 }, { "close" => 100.0 }, { "close" => 110.0 } ]
      indicator = described_class.new(instrument_id: instrument.id, data: { 'day' => all_down }, context: context)
      expect(indicator.value('day', 2)).to eq(0.0)
    end

    it 'returns 50.0 when prices are flat (avg_gain = 0 and avg_loss = 0)' do
      # DESC: 100, 100, 100, 100 → deltas: 0, 0, 0 → both avg_gain and avg_loss are 0
      flat = [ { "close" => 100.0 }, { "close" => 100.0 }, { "close" => 100.0 }, { "close" => 100.0 } ]
      indicator = described_class.new(instrument_id: instrument.id, data: { 'day' => flat }, context: context)
      expect(indicator.value('day', 2)).to eq(50.0)
    end

    it 'caches the result' do
      subject.value('day', 2)
      expect(context[:indicator_cache]["#{instrument.id}:rsi:day:2"]).to be_within(0.0001).of(71.4286)
    end

    it 'normalizes interval symbol to string' do
      expect(subject.value(:day, 2)).to be_within(0.0001).of(71.4286)
    end

    it 'raises IndexError when there are insufficient candles' do
      short_data = { 'day' => candles_desc.first(3) }
      indicator = described_class.new(instrument_id: instrument.id, data: short_data, context: context)
      expect { indicator.value('day', 2) }.to raise_error(IndexError)
    end

    it 'raises KeyError for a missing interval' do
      expect { subject.value('5min', 2) }.to raise_error(KeyError)
    end

    it 'raises ArgumentError for period < 1' do
      expect { subject.value('day', 0) }.to raise_error(ArgumentError)
    end

    it 'works with 5minute interval' do
      data_5m = { '5minute' => candles_desc }
      indicator = described_class.new(instrument_id: instrument.id, data: data_5m, context: context)
      expect(indicator.value('5minute', 2)).to be_within(0.0001).of(71.4286)
    end
  end
end
