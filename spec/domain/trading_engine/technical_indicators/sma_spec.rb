require 'rails_helper'

RSpec.describe TradingEngine::TechnicalIndicators::Sma do
  let(:instrument) { create(:instrument) }
  let(:candle_0) { { "close" => 110.0 } }
  let(:candle_1) { { "close" => 100.0 } }
  let(:candle_2) { { "close" => 90.0 } }
  let(:data) { { 'day' => [ candle_0, candle_1, candle_2 ] } }
  let(:context) { { indicator_cache: {} } }

  subject { described_class.new(instrument_id: instrument.id, data: data, context: context) }

  describe '.compute_dependency' do
    it 'registers max_offset as period - 1' do
      deps = {}
      described_class.compute_dependency('sma', [ 'day', 20 ], deps)
      expect(deps[[ 'sma', 'day' ]]).to eq(19)
    end

    it 'tracks maximum period across multiple calls on same interval' do
      deps = {}
      described_class.compute_dependency('sma', [ 'day', 20 ], deps)
      described_class.compute_dependency('sma', [ 'day', 50 ], deps)
      expect(deps[[ 'sma', 'day' ]]).to eq(49)
    end
  end

  describe '.editor_metadata' do
    it 'returns label, snippet, and documentation' do
      meta = described_class.editor_metadata
      expect(meta[:label]).to eq('sma')
      expect(meta[:snippet]).to include('sma(')
      expect(meta[:documentation]).to be_a(String)
    end
  end

  describe '#value' do
    it 'returns SMA of all candles for the given period' do
      # (110 + 100 + 90) / 3 = 100.0
      expect(subject.value('day', 3)).to eq(100.0)
    end

    it 'averages only the most recent candles for period < total' do
      # (110 + 100) / 2 = 105.0
      expect(subject.value('day', 2)).to eq(105.0)
    end

    it 'equals the close price itself when period is 1' do
      expect(subject.value('day', 1)).to eq(110.0)
    end

    it 'caches the result' do
      subject.value('day', 2)
      subject.value('day', 2)

      expect(context[:indicator_cache]["#{instrument.id}:sma:day:2"]).to eq(105.0)
    end

    it 'normalizes interval symbol to string' do
      expect(subject.value(:day, 2)).to eq(105.0)
    end

    it 'raises IndexError when there are insufficient candles for the period' do
      expect { subject.value('day', 10) }.to raise_error(IndexError)
    end

    it 'raises KeyError for a missing interval' do
      expect { subject.value('5min', 2) }.to raise_error(KeyError)
    end

    it 'raises ArgumentError for period < 1' do
      expect { subject.value('day', 0) }.to raise_error(ArgumentError)
    end

    it 'works with 5minute interval' do
      data_5m = { '5minute' => [ { "close" => 50.0 }, { "close" => 60.0 } ] }
      indicator = described_class.new(instrument_id: instrument.id, data: data_5m, context: context)
      expect(indicator.value('5minute', 2)).to eq(55.0)
    end

    it 'returns a fractional result for non-evenly-divisible values' do
      data_odd = { 'day' => [ { "close" => 10.0 }, { "close" => 20.0 }, { "close" => 30.0 } ] }
      indicator = described_class.new(instrument_id: instrument.id, data: data_odd, context: context)
      # (10 + 20) / 3 is not used; (10 + 20 + 30) / 3 = 20.0 divides evenly
      # Use period 2 on first two: (10 + 20) / 2 = 15.0 — still even
      # Better: test all 3 with a non-round sum
      data_odd = { 'day' => [ { "close" => 10.0 }, { "close" => 20.0 }, { "close" => 11.0 } ] }
      indicator = described_class.new(instrument_id: instrument.id, data: data_odd, context: context)
      # (10 + 20 + 11) / 3 = 41 / 3 = 13.666...
      expect(indicator.value('day', 3)).to be_within(0.001).of(13.667)
    end

    it 'coerces a string period to integer' do
      expect(subject.value('day', '2')).to eq(105.0)
    end

    it 'returns float even when close values are integers' do
      int_data = { 'day' => [ { "close" => 100 }, { "close" => 90 } ] }
      indicator = described_class.new(instrument_id: instrument.id, data: int_data, context: context)
      # Without .to_f this would be 190 / 3 = 63 (integer division)
      expect(indicator.value('day', 2)).to eq(95.0)
      expect(indicator.value('day', 2)).to be_a(Float)
    end

    it 'raises ArgumentError for negative period' do
      expect { subject.value('day', -1) }.to raise_error(ArgumentError)
    end
  end

  describe '.compute_dependency' do
    it 'preserves larger period when a smaller one is registered after' do
      deps = {}
      described_class.compute_dependency('sma', [ 'day', 50 ], deps)
      described_class.compute_dependency('sma', [ 'day', 20 ], deps)
      expect(deps[[ 'sma', 'day' ]]).to eq(49)
    end
  end
end
