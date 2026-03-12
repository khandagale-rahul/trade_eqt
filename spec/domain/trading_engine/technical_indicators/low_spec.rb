require 'rails_helper'

RSpec.describe TradingEngine::TechnicalIndicators::Low do
  let(:instrument) { create(:instrument) }
  let(:candle_0) { { "low" => 90.0 } }
  let(:candle_1) { { "low" => 85.0 } }
  let(:candle_2) { { "low" => 80.0 } }
  let(:data) { { 'day' => [ candle_0, candle_1, candle_2 ] } }
  let(:context) { { indicator_cache: {} } }

  subject { described_class.new(instrument_id: instrument.id, data: data, context: context) }

  describe '.compute_dependency' do
    it 'tracks the interval and uses max(offset, 1) as dependency count' do
      deps = {}
      described_class.compute_dependency('low', [ 'day', 2 ], deps)
      expect(deps[[ 'low', 'day' ]]).to eq(2)
    end

    it 'enforces minimum of 1 even when offset is 0' do
      deps = {}
      described_class.compute_dependency('low', [ 'day', 0 ], deps)
      expect(deps[[ 'low', 'day' ]]).to eq(1)
    end
  end

  describe '.editor_metadata' do
    it 'returns label, snippet, and documentation' do
      meta = described_class.editor_metadata
      expect(meta[:label]).to eq('low')
      expect(meta[:snippet]).to include('low(')
      expect(meta[:documentation]).to be_a(String)
    end
  end

  describe '#value' do
    it 'returns low price for current candle' do
      expect(subject.value('day', 0)).to eq(90.0)
    end

    it 'returns low price for previous candle' do
      expect(subject.value('day', 1)).to eq(85.0)
    end

    it 'returns low price for older candle' do
      expect(subject.value('day', 2)).to eq(80.0)
    end

    it 'defaults candle_number to 0' do
      expect(subject.value('day')).to eq(90.0)
    end

    it 'caches the result' do
      subject.value('day', 0)
      subject.value('day', 0)

      expect(context[:indicator_cache]["#{instrument.id}:low:day:0"]).to eq(90.0)
    end

    it 'normalizes interval to string' do
      symbol_data = { 'day' => [ candle_0 ] }
      indicator = described_class.new(instrument_id: instrument.id, data: symbol_data, context: context)

      expect(indicator.value(:day, 0)).to eq(90.0)
    end

    it 'raises IndexError for invalid offset' do
      expect { subject.value('day', 10) }.to raise_error(IndexError)
    end

    it 'raises KeyError for missing interval' do
      expect { subject.value('5min', 0) }.to raise_error(KeyError)
    end
  end
end
