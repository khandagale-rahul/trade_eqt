class MarketData::Core::CandleBuilder
  MAX_CANDLES_PER_KEY = 100

  # Atomically update today's day candle in a sorted set.
  # Creates a new entry if none exists for today's score; otherwise updates h/l/c in-place.
  LUA_UPDATE_DAY_CANDLE = <<~LUA
    local key = KEYS[1]
    local score = tonumber(ARGV[1])
    local o = tonumber(ARGV[2])
    local h = tonumber(ARGV[3])
    local l = tonumber(ARGV[4])
    local c = tonumber(ARGV[5])

    local existing = redis.call('ZRANGEBYSCORE', key, score, score)

    if #existing == 0 then
      local member = string.format('{"o":%s,"h":%s,"l":%s,"c":%s}', o, h, l, c)
      redis.call('ZADD', key, score, member)
    else
      local data = cjson.decode(existing[1])
      redis.call('ZREM', key, existing[1])
      data.h = math.max(data.h, h)
      data.l = math.min(data.l, l)
      data.c = c
      local new_member = string.format('{"o":%s,"h":%s,"l":%s,"c":%s}', data.o, data.h, data.l, data.c)
      redis.call('ZADD', key, score, new_member)
    end
    return 1
  LUA

  def initialize
    @instrument_buckets = {}
  end

  # Called after LtpAggregator.process_batch with the same ticks array.
  # Detects 5-minute bucket transitions and writes completed candles to Redis sorted sets.
  # When warmup_only: true, only updates in-memory bucket state (no Redis writes).
  def process_batch(ticks, warmup_only: false)
    return if ticks.empty?

    transitions = detect_transitions(ticks)
    return if transitions.empty? || warmup_only

    candle_data = fetch_candle_hashes(transitions)

    instruments_needing_15m = transitions.select { |_, info| info[:prev_bucket] % 900 == 600 }
    preceding_5m = fetch_preceding_5m_candles(instruments_needing_15m)

    push_to_sorted_sets(transitions, candle_data, preceding_5m)
  end

  private

  # Scans ticks for bucket transitions, updating @instrument_buckets as a side effect.
  # Returns a hash of { instrument_id => { prev_bucket:, new_bucket: } } for instruments
  # where the 5-minute bucket changed. Only the first transition per instrument is recorded.
  def detect_transitions(ticks)
    transitions = {}

    ticks.each do |data, instrument_id|
      next unless instrument_id

      bucket = (data["ts"].to_i / 300) * 300
      prev_bucket = @instrument_buckets[instrument_id]

      if prev_bucket && prev_bucket != bucket
        transitions[instrument_id] ||= { prev_bucket: prev_bucket, new_bucket: bucket }
      end

      @instrument_buckets[instrument_id] = bucket
    end

    transitions
  end

  # Pipelined HGETALL for all completed candle hashes from redis_stream (DB 2).
  def fetch_candle_hashes(transitions)
    results = TradeEqt.redis_stream.pipelined do |pipe|
      transitions.each do |instrument_id, info|
        pipe.hgetall("candle:5m:#{instrument_id}:#{info[:prev_bucket]}")
      end
    end

    transitions.keys.each_with_index.each_with_object({}) do |(id, idx), hash|
      hash[id] = results[idx]
    end
  end

  # For instruments completing a 15-minute period, fetch the 2 preceding 5m candles
  # (at period_start and period_start+300) from the candles:5minute sorted set on DB 0.
  def fetch_preceding_5m_candles(instruments_needing_15m)
    return {} if instruments_needing_15m.empty?

    results = TradeEqt.redis.pipelined do |pipe|
      instruments_needing_15m.each do |instrument_id, info|
        period_start = info[:prev_bucket] - 600
        pipe.zrangebyscore("candles:5minute:#{instrument_id}", period_start, period_start + 300)
      end
    end

    instruments_needing_15m.keys.zip(results).to_h
  end

  def push_to_sorted_sets(transitions, candle_data, preceding_5m)
    today_score = Time.zone.today.beginning_of_day.to_i

    TradeEqt.redis.pipelined do |pipe|
      transitions.each do |instrument_id, info|
        candle = candle_data[instrument_id]
        next if candle.nil? || candle.empty?

        o = candle["o"].to_f.round(4)
        h = candle["h"].to_f.round(4)
        l = candle["l"].to_f.round(4)
        c = candle["c"].to_f.round(4)
        prev_bucket = info[:prev_bucket]

        member = JSON.generate({ "o" => o, "h" => h, "l" => l, "c" => c })

        key_5m = "candles:5minute:#{instrument_id}"
        pipe.zadd(key_5m, prev_bucket, member)
        pipe.zremrangebyrank(key_5m, 0, -(MAX_CANDLES_PER_KEY + 1))

        if prev_bucket % 900 == 600 && preceding_5m[instrument_id]&.size == 2
          period_start = prev_bucket - 600
          push_15m_aggregate(pipe, instrument_id, period_start, preceding_5m[instrument_id], h, l, c)
        end

        key_day = "candles:day:#{instrument_id}"
        pipe.eval(LUA_UPDATE_DAY_CANDLE, keys: [ key_day ], argv: [ today_score, o, h, l, c ])
        pipe.zremrangebyrank(key_day, 0, -(MAX_CANDLES_PER_KEY + 1))
      end
    end
  end

  # Aggregates the 3 completed 5m candles into a 15m candle and ZADDs it.
  # preceding_members: array of 2 JSON strings for period_start and period_start+300 candles.
  # The current candle (period_start+600) values are passed directly.
  def push_15m_aggregate(pipe, instrument_id, period_start, preceding_members, last_h, last_l, last_c)
    candles = preceding_members.map { |m| JSON.parse(m) }

    all_highs = candles.map { |c| c["h"].to_f } + [ last_h ]
    all_lows  = candles.map { |c| c["l"].to_f } + [ last_l ]

    agg_o = candles.first["o"].to_f
    agg_h = all_highs.max
    agg_l = all_lows.min
    agg_c = last_c

    member_15m = JSON.generate({ "o" => agg_o, "h" => agg_h, "l" => agg_l, "c" => agg_c })
    key_15m = "candles:15minute:#{instrument_id}"
    pipe.zadd(key_15m, period_start, member_15m)
    pipe.zremrangebyrank(key_15m, 0, -(MAX_CANDLES_PER_KEY + 1))
  end
end
