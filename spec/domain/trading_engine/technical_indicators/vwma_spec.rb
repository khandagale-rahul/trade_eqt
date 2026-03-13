require 'rails_helper'

RSpec.describe TradingEngine::TechnicalIndicators::Vwma do
  let(:instrument) { create(:instrument) }
  let(:candle_0) { { "close" => 110.0, "volume" => 200 } }
  let(:candle_1) { { "close" => 100.0, "volume" => 100 } }
  let(:data) { { 'day' => [ candle_0, candle_1 ] } }
  let(:context) { { indicator_cache: {} } }

  subject { described_class.new(instrument_id: instrument.id, data: data, context: context) }

  describe '.compute_dependency' do
    it 'registers max_offset as period - 1' do
      deps = {}
      described_class.compute_dependency('vwma', [ 'day', 20 ], deps)
      expect(deps[[ 'vwma', 'day' ]]).to eq(19)
    end

    it 'tracks maximum period across multiple calls on same interval' do
      deps = {}
      described_class.compute_dependency('vwma', [ 'day', 20 ], deps)
      described_class.compute_dependency('vwma', [ 'day', 50 ], deps)
      expect(deps[[ 'vwma', 'day' ]]).to eq(49)
    end
  end

  describe '.editor_metadata' do
    it 'returns label, snippet, and documentation' do
      meta = described_class.editor_metadata
      expect(meta[:label]).to eq('vwma')
      expect(meta[:snippet]).to include('vwma(')
      expect(meta[:documentation]).to be_a(String)
    end
  end

  describe '#value' do
    it 'returns volume-weighted average of close prices' do
      # (110*200 + 100*100) / (200+100) = (22000 + 10000) / 300 = 32000/300 ≈ 106.6667
      expect(subject.value('day', 2)).to be_within(0.0001).of(106.6667)
    end

    it 'equals the close price when period is 1' do
      expect(subject.value('day', 1)).to eq(110.0)
    end

    it 'caches the result' do
      subject.value('day', 2)
      subject.value('day', 2)

      expect(context[:indicator_cache]["#{instrument.id}:vwma:day:2"]).to be_within(0.0001).of(106.6667)
    end

    it 'normalizes interval symbol to string' do
      expect(subject.value(:day, 2)).to be_within(0.0001).of(106.6667)
    end

    it 'raises KeyError for a missing interval' do
      expect { subject.value('5min', 2) }.to raise_error(KeyError)
    end

    it 'raises IndexError when there are insufficient candles for the period' do
      expect { subject.value('day', 10) }.to raise_error(IndexError, /Insufficient candles for VWMA\(10\)/)
    end

    it 'raises ArgumentError for period < 1' do
      expect { subject.value('day', 0) }.to raise_error(ArgumentError)
    end

    it 'raises ArgumentError when total volume is zero' do
      zero_volume_data = { 'day' => [ { "close" => 110.0, "volume" => 0 }, { "close" => 100.0, "volume" => 0 } ] }
      indicator = described_class.new(instrument_id: instrument.id, data: zero_volume_data, context: context)
      expect { indicator.value('day', 2) }.to raise_error(ArgumentError, /volume is zero/)
    end

    it 'works with 5minute interval' do
      data_5m = { '5minute' => [ { "close" => 50.0, "volume" => 100 }, { "close" => 60.0, "volume" => 200 } ] }
      indicator = described_class.new(instrument_id: instrument.id, data: data_5m, context: context)
      # (50*100 + 60*200) / (100+200) = (5000+12000)/300 = 17000/300 ≈ 56.6667
      expect(indicator.value('5minute', 2)).to be_within(0.0001).of(56.6667)
    end
  end
end
