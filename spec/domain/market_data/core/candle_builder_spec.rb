require 'rails_helper'

RSpec.describe MarketData::Core::CandleBuilder do
  let(:builder) { described_class.new }
  let(:redis_mock) { instance_double(Redis) }
  let(:redis_stream_mock) { instance_double(Redis) }

  before do
    allow(TradeEqt).to receive(:redis).and_return(redis_mock)
    allow(TradeEqt).to receive(:redis_stream).and_return(redis_stream_mock)
  end

  # Stubs redis_stream pipelined to call the block (so hgetall is tracked) and return
  # an array of candle hashes indexed by instrument position.
  def stub_stream_pipelined(*candle_hashes)
    allow(redis_stream_mock).to receive(:hgetall).and_return(candle_hashes.first)
    allow(redis_stream_mock).to receive(:pipelined) do |&block|
      block.call(redis_stream_mock)
      candle_hashes
    end
  end

  # Stubs redis pipelined for tests where ONLY a write pipeline is expected
  # (no 15m aggregation).
  def stub_redis_write_pipelined
    allow(redis_mock).to receive(:pipelined).and_yield(redis_mock)
  end

  # Stubs redis pipelined for tests where a 15m read pipeline is followed by a write pipeline.
  # Uses a call counter to distinguish the two calls.
  def stub_redis_15m_pipelines(preceding_results)
    call_count = 0
    allow(redis_mock).to receive(:zrangebyscore)
    allow(redis_mock).to receive(:pipelined) do |&blk|
      call_count += 1
      if call_count == 1
        preceding_results  # fetch_preceding_5m_candles: return results without running block
      else
        blk&.call(redis_mock)  # push_to_sorted_sets: yield write pipe
        nil
      end
    end
  end

  # Stubs all common write commands that push_to_sorted_sets calls.
  def allow_write_commands
    allow(redis_mock).to receive(:zadd)
    allow(redis_mock).to receive(:zremrangebyrank)
    allow(redis_mock).to receive(:eval)
  end

  describe '#process_batch' do
    context 'with empty batch' do
      it 'does nothing' do
        expect(redis_mock).not_to receive(:pipelined)
        expect(redis_stream_mock).not_to receive(:pipelined)

        builder.process_batch([])
      end
    end

    context 'with no bucket transitions' do
      it 'updates bucket state but makes no Redis writes' do
        bucket = (Time.zone.now.to_i / 300) * 300
        tick = [ { "ts" => bucket.to_s, "last_price" => "100.0" }, 1 ]

        # Prime the builder with this bucket (no transition on first tick)
        builder.process_batch([ tick ])

        # Second call in same bucket — no transition, no Redis calls
        expect(redis_stream_mock).not_to receive(:pipelined)
        expect(redis_mock).not_to receive(:pipelined)

        builder.process_batch([ tick ])
      end
    end

    context 'when a bucket transition is detected' do
      let(:instrument_id) { 42 }
      # Use a bucket where % 900 == 0 so it does NOT complete a 15m period
      let(:period_start) { (Time.zone.now.to_i / 900) * 900 }
      let(:prev_bucket)  { period_start }
      let(:new_bucket)   { period_start + 300 }

      let(:prev_tick) { [ { "ts" => prev_bucket.to_s, "last_price" => "100.0" }, instrument_id ] }
      let(:new_tick)  { [ { "ts" => new_bucket.to_s,  "last_price" => "105.0" }, instrument_id ] }

      let(:candle_hash) { { "o" => "100.0", "h" => "110.0", "l" => "98.0", "c" => "105.0" } }

      before { builder.process_batch([ prev_tick ]) }

      it 'reads the completed candle hash from redis_stream' do
        allow(redis_stream_mock).to receive(:pipelined) do |&block|
          block.call(redis_stream_mock)
          [ candle_hash ]
        end

        stub_redis_write_pipelined
        allow_write_commands

        expect(redis_stream_mock).to receive(:hgetall)
          .with("candle:5m:#{instrument_id}:#{prev_bucket}")
          .and_return(candle_hash)

        builder.process_batch([ new_tick ])
      end

      it 'writes to the candles:5minute sorted set' do
        stub_stream_pipelined(candle_hash)
        stub_redis_write_pipelined
        allow_write_commands

        builder.process_batch([ new_tick ])

        expected_member = JSON.generate({ "o" => 100.0, "h" => 110.0, "l" => 98.0, "c" => 105.0 })
        expect(redis_mock).to have_received(:zadd)
          .with("candles:5minute:#{instrument_id}", prev_bucket, expected_member)
      end

      it 'trims the 5m sorted set to MAX_CANDLES_PER_KEY entries' do
        stub_stream_pipelined(candle_hash)
        stub_redis_write_pipelined
        allow_write_commands

        builder.process_batch([ new_tick ])

        expect(redis_mock).to have_received(:zremrangebyrank)
          .with("candles:5minute:#{instrument_id}", 0, -(described_class::MAX_CANDLES_PER_KEY + 1))
      end

      it 'updates the day candle via Lua script' do
        stub_stream_pipelined(candle_hash)
        stub_redis_write_pipelined
        allow_write_commands

        today_score = Time.zone.today.beginning_of_day.to_i

        builder.process_batch([ new_tick ])

        expect(redis_mock).to have_received(:eval).with(
          described_class::LUA_UPDATE_DAY_CANDLE,
          keys: [ "candles:day:#{instrument_id}" ],
          argv: [ today_score, 100.0, 110.0, 98.0, 105.0 ]
        )
      end

      it 'trims the day sorted set to MAX_CANDLES_PER_KEY entries' do
        stub_stream_pipelined(candle_hash)
        stub_redis_write_pipelined
        allow_write_commands

        builder.process_batch([ new_tick ])

        expect(redis_mock).to have_received(:zremrangebyrank)
          .with("candles:day:#{instrument_id}", 0, -(described_class::MAX_CANDLES_PER_KEY + 1))
      end

      context 'when candle hash is missing from redis_stream' do
        it 'skips the write for that instrument' do
          stub_stream_pipelined({})
          stub_redis_write_pipelined
          allow_write_commands

          builder.process_batch([ new_tick ])

          expect(redis_mock).not_to have_received(:zadd)
        end
      end
    end

    context 'when a 15-minute period completes' do
      let(:instrument_id) { 99 }
      # prev_bucket % 900 == 600 triggers 15m aggregation
      let(:period_start) { (Time.zone.now.to_i / 900) * 900 }
      let(:prev_bucket)  { period_start + 600 }
      let(:new_bucket)   { prev_bucket + 300 }

      let(:candle_hash) { { "o" => "102.0", "h" => "108.0", "l" => "101.0", "c" => "107.0" } }

      let(:preceding_member_1) { JSON.generate({ "o" => 100.0, "h" => 105.0, "l" => 99.0,  "c" => 103.0 }) }
      let(:preceding_member_2) { JSON.generate({ "o" => 103.0, "h" => 106.0, "l" => 102.0, "c" => 104.0 }) }

      before do
        prev_tick = [ { "ts" => prev_bucket.to_s, "last_price" => "102.0" }, instrument_id ]
        builder.process_batch([ prev_tick ])
      end

      it 'writes to candles:15minute sorted set when period completes' do
        stub_stream_pipelined(candle_hash)
        stub_redis_15m_pipelines([ [ preceding_member_1, preceding_member_2 ] ])
        allow_write_commands

        agg_o = 100.0
        agg_h = [ 105.0, 106.0, 108.0 ].max
        agg_l = [ 99.0, 102.0, 101.0 ].min
        agg_c = 107.0
        expected_member = JSON.generate({ "o" => agg_o, "h" => agg_h, "l" => agg_l, "c" => agg_c })

        new_tick = [ { "ts" => new_bucket.to_s, "last_price" => "107.0" }, instrument_id ]
        builder.process_batch([ new_tick ])

        expect(redis_mock).to have_received(:zadd)
          .with("candles:15minute:#{instrument_id}", period_start, expected_member)
      end

      it 'does not write 15m candle when fewer than 2 preceding candles exist' do
        stub_stream_pipelined(candle_hash)
        stub_redis_15m_pipelines([ [ preceding_member_1 ] ])  # only 1 preceding candle
        allow_write_commands

        new_tick = [ { "ts" => new_bucket.to_s, "last_price" => "107.0" }, instrument_id ]
        builder.process_batch([ new_tick ])

        expect(redis_mock).not_to have_received(:zadd)
          .with("candles:15minute:#{instrument_id}", anything, anything)
      end

      it 'trims the 15m sorted set to MAX_CANDLES_PER_KEY entries' do
        stub_stream_pipelined(candle_hash)
        stub_redis_15m_pipelines([ [ preceding_member_1, preceding_member_2 ] ])
        allow_write_commands

        new_tick = [ { "ts" => new_bucket.to_s, "last_price" => "107.0" }, instrument_id ]
        builder.process_batch([ new_tick ])

        expect(redis_mock).to have_received(:zremrangebyrank)
          .with("candles:15minute:#{instrument_id}", 0, -(described_class::MAX_CANDLES_PER_KEY + 1))
      end
    end

    context 'warmup_only mode' do
      let(:instrument_id) { 7 }
      # Use period_start so transitions don't land on 15m boundaries:
      # prev=period_start(%900=0), warmup=period_start+300(%900=300),
      # third=period_start+600 (prev=%900=300 → no 15m trigger)
      let(:period_start) { (Time.zone.now.to_i / 900) * 900 }
      let(:prev_bucket)  { period_start }
      let(:new_bucket)   { period_start + 300 }

      it 'updates bucket state without writing to Redis' do
        prev_tick = [ { "ts" => prev_bucket.to_s, "last_price" => "100.0" }, instrument_id ]
        builder.process_batch([ prev_tick ])

        expect(redis_stream_mock).not_to receive(:pipelined)
        expect(redis_mock).not_to receive(:pipelined)

        new_tick = [ { "ts" => new_bucket.to_s, "last_price" => "105.0" }, instrument_id ]
        builder.process_batch([ new_tick ], warmup_only: true)
      end

      it 'updates bucket state so the next normal batch detects from the correct bucket' do
        prev_tick   = [ { "ts" => prev_bucket.to_s, "last_price" => "100.0" }, instrument_id ]
        warmup_tick = [ { "ts" => new_bucket.to_s,  "last_price" => "105.0" }, instrument_id ]

        builder.process_batch([ prev_tick ])
        builder.process_batch([ warmup_tick ], warmup_only: true)

        # third_bucket = period_start+600; prev for that transition = new_bucket = period_start+300 (%900=300, no 15m)
        third_bucket = period_start + 600
        next_tick    = [ { "ts" => third_bucket.to_s, "last_price" => "110.0" }, instrument_id ]
        candle_hash  = { "o" => "105.0", "h" => "108.0", "l" => "104.0", "c" => "107.0" }

        allow(redis_stream_mock).to receive(:pipelined) do |&block|
          block.call(redis_stream_mock)
          [ candle_hash ]
        end

        stub_redis_write_pipelined
        allow_write_commands

        # Must fetch candle for new_bucket (warmup bucket), not prev_bucket
        expect(redis_stream_mock).to receive(:hgetall)
          .with("candle:5m:#{instrument_id}:#{new_bucket}")
          .and_return(candle_hash)

        builder.process_batch([ next_tick ])
      end
    end

    context 'with multiple instruments in one batch' do
      let(:bucket_base)   { (Time.zone.now.to_i / 900) * 900 }
      # Instrument 1 transitions from bucket_base to bucket_base+300 (% 900 = 0, not 15m)
      # Instrument 2 transitions from bucket_base+300 to bucket_base+600 (% 900 = 300, not 15m)
      let(:bucket_a_prev) { bucket_base }
      let(:bucket_a_new)  { bucket_base + 300 }
      let(:bucket_b_prev) { bucket_base + 300 }
      let(:bucket_b_new)  { bucket_base + 600 }

      let(:candle_1) { { "o" => "100.0", "h" => "105.0", "l" => "99.0",  "c" => "103.0" } }
      let(:candle_2) { { "o" => "200.0", "h" => "210.0", "l" => "198.0", "c" => "205.0" } }

      before do
        tick_a1 = [ { "ts" => bucket_a_prev.to_s, "last_price" => "100.0" }, 1 ]
        tick_b1 = [ { "ts" => bucket_b_prev.to_s, "last_price" => "200.0" }, 2 ]
        builder.process_batch([ tick_a1, tick_b1 ])
      end

      it 'reads candle hashes for both instruments in one pipeline call' do
        allow(redis_stream_mock).to receive(:hgetall).with("candle:5m:1:#{bucket_a_prev}").and_return(candle_1)
        allow(redis_stream_mock).to receive(:hgetall).with("candle:5m:2:#{bucket_b_prev}").and_return(candle_2)
        allow(redis_stream_mock).to receive(:pipelined) do |&block|
          block.call(redis_stream_mock)
          [ candle_1, candle_2 ]
        end

        stub_redis_write_pipelined
        allow_write_commands

        expect(redis_stream_mock).to receive(:pipelined).once

        tick_a2 = [ { "ts" => bucket_a_new.to_s, "last_price" => "105.0" }, 1 ]
        tick_b2 = [ { "ts" => bucket_b_new.to_s, "last_price" => "205.0" }, 2 ]
        builder.process_batch([ tick_a2, tick_b2 ])
      end

      it 'writes 5m candles for both instruments' do
        allow(redis_stream_mock).to receive(:hgetall).and_return(candle_1)
        allow(redis_stream_mock).to receive(:pipelined) do |&block|
          block.call(redis_stream_mock)
          [ candle_1, candle_2 ]
        end

        stub_redis_write_pipelined
        allow_write_commands

        tick_a2 = [ { "ts" => bucket_a_new.to_s, "last_price" => "105.0" }, 1 ]
        tick_b2 = [ { "ts" => bucket_b_new.to_s, "last_price" => "205.0" }, 2 ]
        builder.process_batch([ tick_a2, tick_b2 ])

        expect(redis_mock).to have_received(:zadd).with("candles:5minute:1", bucket_a_prev, anything)
        expect(redis_mock).to have_received(:zadd).with("candles:5minute:2", bucket_b_prev, anything)
      end
    end

    context 'with nil instrument_ids' do
      it 'skips ticks without an instrument_id' do
        bucket = (Time.zone.now.to_i / 300) * 300
        nil_tick = [ { "ts" => bucket.to_s, "last_price" => "100.0" }, nil ]

        expect(redis_stream_mock).not_to receive(:pipelined)

        builder.process_batch([ nil_tick ])
      end
    end
  end

  describe 'LUA_UPDATE_DAY_CANDLE' do
    it 'is defined and references expected operations' do
      lua = described_class::LUA_UPDATE_DAY_CANDLE
      expect(lua).to include('ZRANGEBYSCORE')
      expect(lua).to include('ZREM')
      expect(lua).to include('ZADD')
      expect(lua).to include('string.format')
      expect(lua).to include('cjson.decode')
      expect(lua).to include('math.max')
      expect(lua).to include('math.min')
    end
  end
end
