require 'rails_helper'

RSpec.describe TradingEngine::TechnicalIndicators::Macd do
  let(:instrument) { create(:instrument) }
  # fast=2, slow=3, requires 6 candles (DESC order — index 0 is most recent)
  # Chronological: [80, 90, 100, 110, 120, 130]
  #
  # Slow EMA (period=3): k=0.5, seed=(80+90+100)/3=90
  #   seed = 90, then apply over closes_chrono.drop(3) = [110, 120, 130]
  #   ema = 110*0.5 + 90*0.5 = 100
  #   ema = 120*0.5 + 100*0.5 = 110
  #   ema = 130*0.5 + 110*0.5 = 120 => slow_ema = 120.0
  #
  # Fast EMA (period=2): k=2/3, seed=(80+90)/2=85
  #   apply over closes_chrono.drop(2) = [100, 110, 120, 130]
  #   ema = 100*(2/3) + 85*(1/3) = 66.667 + 28.333 = 95
  #   ema = 110*(2/3) + 95*(1/3) = 73.333 + 31.667 = 105
  #   ema = 120*(2/3) + 105*(1/3) = 80 + 35 = 115
  #   ema = 130*(2/3) + 115*(1/3) = 86.667 + 38.333 = 125 => fast_ema = 125.0
  #
  # MACD = 125.0 - 120.0 = 5.0
  let(:candles) do
    [
      { "close" => 130.0 },
      { "close" => 120.0 },
      { "close" => 110.0 },
      { "close" => 100.0 },
      { "close" =>  90.0 },
      { "close" =>  80.0 }
    ]
  end
  let(:data)    { { 'day' => candles } }
  let(:context) { { indicator_cache: {} } }

  subject { described_class.new(instrument_id: instrument.id, data: data, context: context) }

  describe '.compute_dependency' do
    it 'registers max_offset as (slow * 2) - 1' do
      deps = {}
      described_class.compute_dependency('macd', [ 'day', 12, 26 ], deps)
      expect(deps[[ 'macd', 'day' ]]).to eq(51)
    end

    it 'tracks maximum across multiple calls on same interval' do
      deps = {}
      described_class.compute_dependency('macd', [ 'day', 12, 26 ], deps)
      described_class.compute_dependency('macd', [ 'day', 12, 50 ], deps)
      expect(deps[[ 'macd', 'day' ]]).to eq(99)
    end

    it 'uses default slow=26 when slow is omitted' do
      deps = {}
      described_class.compute_dependency('macd', [ 'day' ], deps)
      expect(deps[[ 'macd', 'day' ]]).to eq(51)
    end

    it 'uses default slow=26 when only fast is provided' do
      deps = {}
      described_class.compute_dependency('macd', [ 'day', 12 ], deps)
      expect(deps[[ 'macd', 'day' ]]).to eq(51)
    end
  end

  describe '.editor_metadata' do
    it 'returns label, snippet, and documentation' do
      meta = described_class.editor_metadata
      expect(meta[:label]).to eq('macd')
      expect(meta[:snippet]).to include('macd(')
      expect(meta[:documentation]).to be_a(String)
    end
  end

  describe '#value' do
    it 'returns the correct MACD value' do
      expect(subject.value('day', 2, 3)).to eq(5.0)
    end

    it 'caches the result' do
      subject.value('day', 2, 3)
      subject.value('day', 2, 3)

      expect(context[:indicator_cache]["#{instrument.id}:macd:day:2:3"]).to eq(5.0)
    end

    it 'normalizes interval symbol to string' do
      expect(subject.value(:day, 2, 3)).to eq(5.0)
    end

    it 'raises ArgumentError when fast >= slow' do
      expect { subject.value('day', 3, 3) }.to raise_error(ArgumentError, /fast must be < slow/)
    end

    it 'raises ArgumentError when fast < 1' do
      expect { subject.value('day', 0, 3) }.to raise_error(ArgumentError, /fast must be >= 1/)
    end

    it 'raises ArgumentError when slow < 1' do
      expect { subject.value('day', 1, 0) }.to raise_error(ArgumentError, /slow must be >= 1/)
    end

    it 'raises KeyError for a missing interval' do
      expect { subject.value('5min', 2, 3) }.to raise_error(KeyError)
    end

    it 'raises IndexError when there are insufficient candles' do
      expect { subject.value('day', 12, 26) }.to raise_error(IndexError)
    end

    it 'uses default fast=12 and slow=26 parameters' do
      candles_52 = Array.new(52) { |i| { "close" => 100.0 + i } }
      indicator = described_class.new(instrument_id: instrument.id, data: { 'day' => candles_52 }, context: context)
      expect { indicator.value('day') }.not_to raise_error
    end
  end
end
