require 'rails_helper'

RSpec.describe TradingEngine::TechnicalIndicators::StochK do
  let(:instrument) { create(:instrument) }
  # period=3 — candles are DESC (index 0 is most recent)
  # highest_high = 110, lowest_low = 85, range = 25
  # current_close = 105
  # %K = (105 - 85) / 25 * 100 = 80.0
  let(:candle_0) { { "high" => 110.0, "low" =>  90.0, "close" => 105.0 } }
  let(:candle_1) { { "high" => 108.0, "low" =>  85.0, "close" => 100.0 } }
  let(:candle_2) { { "high" => 105.0, "low" =>  88.0, "close" =>  95.0 } }
  let(:data)     { { 'day' => [ candle_0, candle_1, candle_2 ] } }
  let(:context)  { { indicator_cache: {} } }

  subject { described_class.new(instrument_id: instrument.id, data: data, context: context) }

  describe '.compute_dependency' do
    it 'registers max_offset as period - 1' do
      deps = {}
      described_class.compute_dependency('stoch_k', [ 'day', 14 ], deps)
      expect(deps[[ 'stoch_k', 'day' ]]).to eq(13)
    end

    it 'tracks maximum across multiple calls on same interval' do
      deps = {}
      described_class.compute_dependency('stoch_k', [ 'day', 14 ], deps)
      described_class.compute_dependency('stoch_k', [ 'day', 20 ], deps)
      expect(deps[[ 'stoch_k', 'day' ]]).to eq(19)
    end

    it 'uses default period=14 when period is omitted' do
      deps = {}
      described_class.compute_dependency('stoch_k', [ 'day' ], deps)
      expect(deps[[ 'stoch_k', 'day' ]]).to eq(13)
    end
  end

  describe '.editor_metadata' do
    it 'returns label, snippet, and documentation' do
      meta = described_class.editor_metadata
      expect(meta[:label]).to eq('stoch_k')
      expect(meta[:snippet]).to include('stoch_k(')
      expect(meta[:documentation]).to be_a(String)
    end
  end

  describe '#value' do
    it 'returns the correct Stochastic %K' do
      expect(subject.value('day', 3)).to eq(80.0)
    end

    it 'caches the result' do
      subject.value('day', 3)
      subject.value('day', 3)

      expect(context[:indicator_cache]["#{instrument.id}:stoch_k:day:3"]).to eq(80.0)
    end

    it 'normalizes interval symbol to string' do
      expect(subject.value(:day, 3)).to eq(80.0)
    end

    it 'raises ArgumentError for period < 1' do
      expect { subject.value('day', 0) }.to raise_error(ArgumentError, /period must be >= 1/)
    end

    it 'returns 50.0 when high/low range is zero' do
      flat_candles = Array.new(3) { { "high" => 100.0, "low" => 100.0, "close" => 100.0 } }
      indicator = described_class.new(instrument_id: instrument.id, data: { 'day' => flat_candles }, context: context)
      expect(indicator.value('day', 3)).to eq(50.0)
    end

    it 'raises KeyError for a missing interval' do
      expect { subject.value('5min', 3) }.to raise_error(KeyError)
    end

    it 'raises IndexError when there are insufficient candles' do
      expect { subject.value('day', 10) }.to raise_error(IndexError, /Insufficient candles for StochK\(10\): need 10, got 3/)
    end

    it 'uses default period of 14' do
      candles_14 = Array.new(14) { |i| { "high" => 110.0 - i, "low" => 90.0 - i, "close" => 100.0 - i } }
      indicator = described_class.new(instrument_id: instrument.id, data: { 'day' => candles_14 }, context: context)
      expect { indicator.value('day') }.not_to raise_error
    end

    it 'works with 5minute interval' do
      data_5m = { '5minute' => [ candle_0, candle_1, candle_2 ] }
      indicator = described_class.new(instrument_id: instrument.id, data: data_5m, context: context)
      expect(indicator.value('5minute', 3)).to eq(80.0)
    end
  end
end
