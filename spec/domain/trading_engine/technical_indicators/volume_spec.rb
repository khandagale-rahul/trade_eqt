require 'rails_helper'

RSpec.describe TradingEngine::TechnicalIndicators::Volume do
  let(:instrument) { create(:instrument) }
  let(:candle_0) { { "volume" => 500_000 } }
  let(:candle_1) { { "volume" => 300_000 } }
  let(:candle_2) { { "volume" => 150_000 } }
  let(:data) { { 'day' => [ candle_0, candle_1, candle_2 ] } }
  let(:context) { { indicator_cache: {} } }

  subject { described_class.new(instrument_id: instrument.id, data: data, context: context) }

  describe '.compute_dependency' do
    it 'tracks the interval and uses max(offset, 1) as dependency count' do
      deps = {}
      described_class.compute_dependency('volume', [ 'day', 2 ], deps)
      expect(deps[[ 'volume', 'day' ]]).to eq(2)
    end

    it 'enforces minimum of 1 even when offset is 0' do
      deps = {}
      described_class.compute_dependency('volume', [ 'day', 0 ], deps)
      expect(deps[[ 'volume', 'day' ]]).to eq(1)
    end

    it 'tracks maximum offset across multiple calls on same interval' do
      deps = {}
      described_class.compute_dependency('volume', [ 'day', 1 ], deps)
      described_class.compute_dependency('volume', [ 'day', 3 ], deps)
      expect(deps[[ 'volume', 'day' ]]).to eq(3)
    end
  end

  describe '.editor_metadata' do
    it 'returns label, snippet, and documentation' do
      meta = described_class.editor_metadata
      expect(meta[:label]).to eq('volume')
      expect(meta[:snippet]).to include('volume(')
      expect(meta[:documentation]).to be_a(String)
    end
  end

  describe '#value' do
    it 'returns volume for current candle (offset 0)' do
      expect(subject.value('day', 0)).to eq(500_000)
    end

    it 'returns volume for previous candle (offset 1)' do
      expect(subject.value('day', 1)).to eq(300_000)
    end

    it 'defaults candle_number to 0' do
      expect(subject.value('day')).to eq(500_000)
    end

    it 'caches the result' do
      subject.value('day', 0)
      subject.value('day', 0)

      expect(context[:indicator_cache]["#{instrument.id}:volume:day:0"]).to eq(500_000)
    end

    it 'normalizes interval to string' do
      symbol_data = { 'day' => [ candle_0 ] }
      indicator = described_class.new(instrument_id: instrument.id, data: symbol_data, context: context)

      expect(indicator.value(:day, 0)).to eq(500_000)
    end

    it 'raises IndexError for invalid offset' do
      expect { subject.value('day', 10) }.to raise_error(IndexError)
    end

    it 'raises KeyError for missing interval' do
      expect { subject.value('5min', 0) }.to raise_error(KeyError)
    end

    it 'works with 5minute interval' do
      data_5m = { '5minute' => [ { "volume" => 100_000 }, { "volume" => 80_000 } ] }
      indicator = described_class.new(instrument_id: instrument.id, data: data_5m, context: context)
      expect(indicator.value('5minute', 0)).to eq(100_000)
    end
  end
end
