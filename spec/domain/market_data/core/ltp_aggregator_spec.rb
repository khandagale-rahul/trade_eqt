require 'rails_helper'

RSpec.describe MarketData::Core::LtpAggregator do
  describe '.process_batch' do
    let(:redis_mock) { instance_double(Redis) }
    let(:redis_stream_mock) { instance_double(Redis) }
    let(:instrument_id) { 42 }
    let(:tick_time) { Time.zone.local(2024, 1, 15, 10, 30, 45) }
    let(:data) do
      {
        'instrument_token' => '123456',
        'last_price' => '2500.50',
        'ts' => tick_time.to_i.to_s
      }
    end

    before do
      allow(TradeEqt).to receive(:redis).and_return(redis_mock)
      allow(TradeEqt).to receive(:redis_stream).and_return(redis_stream_mock)
      allow(redis_mock).to receive(:pipelined).and_yield(redis_mock)
      allow(redis_stream_mock).to receive(:pipelined).and_yield(redis_stream_mock)
      allow(redis_mock).to receive(:setex)
      allow(redis_mock).to receive(:eval)
      allow(redis_stream_mock).to receive(:eval)
    end

    it 'pipelines LTP writes to remote Redis' do
      expect(redis_mock).to receive(:setex).with(
        "ltp:#{instrument_id}",
        1.hour.to_i,
        '2500.50'
      )

      described_class.process_batch([ [ data, instrument_id ] ])
    end

    it 'pipelines OHLC updates to local Redis using tick timestamp' do
      expected_bucket = (tick_time.to_i / 300) * 300
      expected_key = "candle:5m:#{instrument_id}:#{expected_bucket}"

      expect(redis_stream_mock).to receive(:eval).with(
        described_class::LUA_CANDLE_UPDATE,
        keys: [ expected_key ],
        argv: [ 2500.5, tick_time.to_i ]
      )

      described_class.process_batch([ [ data, instrument_id ] ])
    end

    it 'upserts 5-minute candle sorted set with correct bucket score' do
      expected_bucket = (tick_time.to_i / 300) * 300

      expect(redis_mock).to receive(:eval).with(
        described_class::LUA_UPSERT_CANDLE,
        keys: [ "candles:5minute:#{instrument_id}" ],
        argv: [ expected_bucket, 2500.5, described_class::MAX_CANDLES ]
      )

      described_class.process_batch([ [ data, instrument_id ] ])
    end

    it 'upserts 15-minute candle sorted set with correct bucket score' do
      expected_bucket = (tick_time.to_i / 900) * 900

      expect(redis_mock).to receive(:eval).with(
        described_class::LUA_UPSERT_CANDLE,
        keys: [ "candles:15minute:#{instrument_id}" ],
        argv: [ expected_bucket, 2500.5, described_class::MAX_CANDLES ]
      )

      described_class.process_batch([ [ data, instrument_id ] ])
    end

    it 'upserts day candle sorted set with beginning-of-day score' do
      today_score = Time.zone.today.beginning_of_day.to_i

      expect(redis_mock).to receive(:eval).with(
        described_class::LUA_UPSERT_CANDLE,
        keys: [ "candles:day:#{instrument_id}" ],
        argv: [ today_score, 2500.5, described_class::MAX_CANDLES ]
      )

      described_class.process_batch([ [ data, instrument_id ] ])
    end

    it 'sends all DB 0 commands (SETEX + 3 sorted set evals) in a single pipeline' do
      expect(redis_mock).to receive(:pipelined).once.and_yield(redis_mock)
      expect(redis_mock).to receive(:setex).once
      expect(redis_mock).to receive(:eval).exactly(3).times

      described_class.process_batch([ [ data, instrument_id ] ])
    end

    it 'processes multiple ticks in a single batch' do
      tick1 = { 'last_price' => '100.0', 'ts' => Time.zone.now.to_i.to_s }
      tick2 = { 'last_price' => '200.0', 'ts' => Time.zone.now.to_i.to_s }

      expect(redis_mock).to receive(:setex).twice
      expect(redis_mock).to receive(:eval).exactly(6).times
      expect(redis_stream_mock).to receive(:eval).twice

      described_class.process_batch([ [ tick1, 1 ], [ tick2, 2 ] ])
    end

    it 'skips ticks with nil instrument_id' do
      expect(redis_mock).not_to receive(:setex)
      expect(redis_mock).not_to receive(:eval)
      expect(redis_stream_mock).not_to receive(:eval)

      described_class.process_batch([ [ data, nil ] ])
    end

    it 'handles empty batch' do
      expect(redis_mock).not_to receive(:pipelined)
      expect(redis_stream_mock).not_to receive(:pipelined)

      described_class.process_batch([])
    end

    context 'with recovery: true' do
      it 'skips LTP and sorted set writes on DB 0' do
        expect(redis_mock).not_to receive(:pipelined)
        expect(redis_mock).not_to receive(:setex)
        expect(redis_mock).not_to receive(:eval)

        described_class.process_batch([ [ data, instrument_id ] ], recovery: true)
      end

      it 'still writes candle hashes to DB 2' do
        expected_bucket = (tick_time.to_i / 300) * 300
        expected_key = "candle:5m:#{instrument_id}:#{expected_bucket}"

        expect(redis_stream_mock).to receive(:eval).with(
          described_class::LUA_CANDLE_UPDATE,
          keys: [ expected_key ],
          argv: [ 2500.5, tick_time.to_i ]
        )

        described_class.process_batch([ [ data, instrument_id ] ], recovery: true)
      end
    end

    it 'uses 5-minute boundary for bucket timestamp' do
      freeze_time = Time.zone.local(2024, 1, 15, 10, 32, 45)
      expected_bucket = (freeze_time.to_i / 300) * 300

      data_with_time = data.merge('ts' => freeze_time.to_i.to_s)

      expect(redis_stream_mock).to receive(:eval).with(
        anything,
        keys: [ "candle:5m:#{instrument_id}:#{expected_bucket}" ],
        argv: anything
      )

      described_class.process_batch([ [ data_with_time, instrument_id ] ])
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

  describe 'LUA_UPSERT_CANDLE script' do
    subject(:lua) { described_class::LUA_UPSERT_CANDLE }

    it 'uses ZRANGEBYSCORE to find existing candle by score' do
      expect(lua).to include('ZRANGEBYSCORE')
    end

    it 'creates new candle with ZADD when none exists' do
      expect(lua).to include('ZADD')
    end

    it 'removes old member before adding updated one' do
      expect(lua).to include('ZREM')
    end

    it 'trims sorted set on new candle creation' do
      expect(lua).to include('ZREMRANGEBYRANK')
    end

    it 'uses cjson to decode existing member' do
      expect(lua).to include('cjson.decode')
    end

    it 'uses math.max and math.min for high/low updates' do
      expect(lua).to include('math.max')
      expect(lua).to include('math.min')
    end
  end
end
