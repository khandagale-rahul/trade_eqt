require 'rails_helper'

RSpec.describe TradingEngine::TechnicalIndicators::Atr do
  let(:instrument) { create(:instrument) }
  # period=2 needs 4 candles (2×period), DESC order — index 0 is most recent
  # TRs (TR[i] uses candle[i] as current, candle[i+1] as prev_close):
  # TR[2] = max(108-92, |108-98|, |92-98|) = max(16, 10, 6) = 16
  # TR[1] = max(110-95, |110-100|, |95-100|) = max(15, 10, 5) = 15
  # TR[0] = max(112-97, |112-105|, |97-105|) = max(15,  7, 8) = 15
  # Seed ATR (SMA of oldest period TRs) = (TR[2]+TR[1])/2 = (16+15)/2 = 15.5
  # Wilder smooth with TR[0]=15: (15.5*1 + 15)/2 = 15.25
  let(:candle_0) { { "high" => 112.0, "low" => 97.0, "close" => 108.0 } }
  let(:candle_1) { { "high" => 110.0, "low" => 95.0, "close" => 105.0 } }
  let(:candle_2) { { "high" => 108.0, "low" => 92.0, "close" => 100.0 } }
  let(:candle_3) { { "high" => 105.0, "low" => 90.0, "close" => 98.0  } }
  let(:data) { { 'day' => [ candle_0, candle_1, candle_2, candle_3 ] } }
  let(:context) { { indicator_cache: {} } }

  subject { described_class.new(instrument_id: instrument.id, data: data, context: context) }

  describe '.compute_dependency' do
    it 'registers max_offset as (period * 2) - 1' do
      deps = {}
      described_class.compute_dependency('atr', [ 'day', 14 ], deps)
      expect(deps[[ 'atr', 'day' ]]).to eq(27)
    end

    it 'tracks maximum period across multiple calls on same interval' do
      deps = {}
      described_class.compute_dependency('atr', [ 'day', 14 ], deps)
      described_class.compute_dependency('atr', [ 'day', 20 ], deps)
      expect(deps[[ 'atr', 'day' ]]).to eq(39)
    end

    it 'uses default period=14 when period is omitted' do
      deps = {}
      described_class.compute_dependency('atr', [ 'day' ], deps)
      expect(deps[[ 'atr', 'day' ]]).to eq(27)
    end
  end

  describe '.editor_metadata' do
    it 'returns label, snippet, and documentation' do
      meta = described_class.editor_metadata
      expect(meta[:label]).to eq('atr')
      expect(meta[:snippet]).to include('atr(')
      expect(meta[:documentation]).to be_a(String)
    end
  end

  describe '#value' do
    it 'returns the correct ATR (Wilder-smoothed)' do
      expect(subject.value('day', 2)).to eq(15.25)
    end

    it 'caches the result' do
      subject.value('day', 2)
      subject.value('day', 2)

      expect(context[:indicator_cache]["#{instrument.id}:atr:day:2"]).to eq(15.25)
    end

    it 'normalizes interval symbol to string' do
      expect(subject.value(:day, 2)).to eq(15.25)
    end

    it 'raises KeyError for a missing interval' do
      expect { subject.value('5min', 2) }.to raise_error(KeyError)
    end

    it 'raises IndexError when there are insufficient candles for the period' do
      expect { subject.value('day', 10) }.to raise_error(IndexError)
    end

    it 'raises ArgumentError for period < 1' do
      expect { subject.value('day', 0) }.to raise_error(ArgumentError)
    end

    it 'uses default period of 14' do
      candles_28 = Array.new(28) { |i| { "high" => 110.0 - i, "low" => 90.0 - i, "close" => 100.0 - i } }
      indicator = described_class.new(instrument_id: instrument.id, data: { 'day' => candles_28 }, context: context)
      expect { indicator.value('day') }.not_to raise_error
    end

    it 'works with 5minute interval' do
      data_5m = { '5minute' => [ candle_0, candle_1, candle_2, candle_3 ] }
      indicator = described_class.new(instrument_id: instrument.id, data: data_5m, context: context)
      expect(indicator.value('5minute', 2)).to eq(15.25)
    end
  end
end
