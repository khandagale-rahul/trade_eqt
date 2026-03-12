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
  end
end
