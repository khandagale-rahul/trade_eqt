require 'rails_helper'

RSpec.describe Zerodha::Websocket::Tick::Aggregator do
  describe '.process' do
    let(:redis_mock) { instance_double(Redis) }
    let(:instrument_id) { 42 }
    let(:data) do
      {
        'instrument_token' => '123456',
        'last_price' => '2500.50',
        'ts' => Time.zone.local(2024, 1, 15, 10, 30, 45).to_i.to_s
      }
    end

    let(:redis_stream_mock) { instance_double(Redis) }

    before do
      allow(TradeEqt).to receive(:redis).and_return(redis_mock)
      allow(TradeEqt).to receive(:redis_stream).and_return(redis_stream_mock)
      allow(redis_stream_mock).to receive(:eval)
      allow(redis_mock).to receive(:setex) # Allow LTP caching
    end

    it 'calls Redis eval with Lua script using instrument_id' do
      expected_bucket = (Time.zone.local(2024, 1, 15, 10, 30, 45).to_i / 300) * 300
      expected_key = "candle:5m:#{instrument_id}:#{expected_bucket}"

      expect(redis_stream_mock).to receive(:eval).with(
        described_class::LUA_CANDLE_UPDATE,
        keys: [ expected_key ],
        argv: [ 2500.5, anything ]
      )

      described_class.process(data, instrument_id)
    end

    it 'uses 5-minute boundary for bucket timestamp' do
      # 10:32:45 should bucket to 10:30:00
      freeze_time = Time.zone.local(2024, 1, 15, 10, 32, 45)
      expected_bucket = (freeze_time.to_i / 300) * 300

      data_with_time = data.merge('ts' => freeze_time.to_i.to_s)

      expect(redis_stream_mock).to receive(:eval).with(
        anything,
        keys: [ "candle:5m:#{instrument_id}:#{expected_bucket}" ],
        argv: anything
      )

      described_class.process(data_with_time, instrument_id)
    end

    it 'caches LTP with 7-hour expiry' do
      expect(redis_mock).to receive(:setex).with(
        "zerodha:ltp:#{instrument_id}",
        7.hours.to_i,
        2500.5
      )

      described_class.process(data, instrument_id)
    end

    it 'converts price to float' do
      expect(redis_stream_mock).to receive(:eval).with(
        anything,
        keys: anything,
        argv: [ 2500.5, anything ]
      )

      described_class.process(data, instrument_id)
    end
  end

  describe 'LUA_CANDLE_UPDATE script' do
    it 'is defined' do
      expect(described_class::LUA_CANDLE_UPDATE).to be_a(String)
      expect(described_class::LUA_CANDLE_UPDATE).to include('HSET')
      expect(described_class::LUA_CANDLE_UPDATE).to include('EXISTS')
      expect(described_class::LUA_CANDLE_UPDATE).to include('EXPIRE')
    end

    it 'handles new candle creation' do
      expect(described_class::LUA_CANDLE_UPDATE).to include('"o"')
      expect(described_class::LUA_CANDLE_UPDATE).to include('"h"')
      expect(described_class::LUA_CANDLE_UPDATE).to include('"l"')
      expect(described_class::LUA_CANDLE_UPDATE).to include('"c"')
    end

    it 'uses math.max and math.min for updates' do
      expect(described_class::LUA_CANDLE_UPDATE).to include('math.max')
      expect(described_class::LUA_CANDLE_UPDATE).to include('math.min')
    end

    it 'sets 15 minute expiry' do
      expect(described_class::LUA_CANDLE_UPDATE).to include('EXPIRE', '900')
    end
  end
end
