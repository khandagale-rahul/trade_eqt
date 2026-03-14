require 'rails_helper'

RSpec.describe TradingEngine::TechnicalIndicators::Base do
  let(:instrument) { create(:instrument) }
  let(:candle) { { "open" => 100.0, "high" => 120.0, "low" => 90.0, "close" => 110.0 } }
  let(:data) { { 'day' => [ candle ] } }
  let(:context) { { indicator_cache: {} } }

  subject { described_class.new(instrument_id: instrument.id, data: data, context: context) }

  describe '#initialize' do
    it 'sets instrument_id' do
      expect(subject.instrument_id).to eq(instrument.id)
    end

    it 'sets data' do
      expect(subject.data).to eq(data)
    end

    it 'sets context' do
      expect(subject.context).to eq(context)
    end

    it 'defaults context to empty hash' do
      indicator = described_class.new(instrument_id: instrument.id, data: data)
      expect(indicator.context).to eq({})
    end
  end

  describe '#value' do
    it 'raises NotImplementedError' do
      expect { subject.value }.to raise_error(
        NotImplementedError,
        /must implement #value/
      )
    end
  end

  describe '#normalize_interval' do
    it 'converts interval to string' do
      expect(subject.send(:normalize_interval, :day)).to eq('day')
      expect(subject.send(:normalize_interval, 'day')).to eq('day')
    end
  end

  describe '#normalize_offset' do
    it 'converts offset to integer' do
      expect(subject.send(:normalize_offset, '5')).to eq(5)
      expect(subject.send(:normalize_offset, 5)).to eq(5)
    end

    it 'defaults to 0 for nil' do
      expect(subject.send(:normalize_offset, nil)).to eq(0)
    end
  end

  describe '#candles' do
    it 'returns candles for given interval' do
      expect(subject.send(:candles, 'day')).to eq([ candle ])
    end

    it 'raises KeyError for missing interval' do
      expect {
        subject.send(:candles, 'unknown')
      }.to raise_error(KeyError, /No candle data loaded for interval=unknown/)
    end
  end

  describe '#candle_at' do
    it 'returns candle at specified offset' do
      expect(subject.send(:candle_at, 'day', 0)).to eq(candle)
    end

    it 'raises IndexError for invalid offset' do
      expect {
        subject.send(:candle_at, 'day', 10)
      }.to raise_error(IndexError, /No candle at offset=10/)
    end
  end

  describe '#cache_fetch' do
    it 'caches results by instrument and key' do
      call_count = 0

      2.times do
        subject.send(:cache_fetch, 'test_key') { call_count += 1 }
      end

      expect(call_count).to eq(1)
    end

    it 'uses instrument id in cache key' do
      result = subject.send(:cache_fetch, 'test') { 'value' }
      expect(context[:indicator_cache]["#{instrument.id}:test"]).to eq('value')
    end

    it 'correctly caches a falsy value (false) without re-executing the block' do
      call_count = 0

      2.times do
        subject.send(:cache_fetch, 'falsy_key') { call_count += 1; false }
      end

      expect(call_count).to eq(1)
      expect(context[:indicator_cache]["#{instrument.id}:falsy_key"]).to eq(false)
    end

    it 'correctly caches zero without re-executing the block' do
      call_count = 0

      2.times do
        subject.send(:cache_fetch, 'zero_key') { call_count += 1; 0.0 }
      end

      expect(call_count).to eq(1)
      expect(context[:indicator_cache]["#{instrument.id}:zero_key"]).to eq(0.0)
    end
  end
end
