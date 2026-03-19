class MarketData::Core::LtpAggregator
  MAX_CANDLES = 100

  # Atomically update an in-progress candle hash on redis_stream (DB 2).
  # Used by Flush5mJob to persist completed 5m candles to PostgreSQL.
  LUA_CANDLE_UPDATE = <<~LUA
    local key = KEYS[1]
    local price = tonumber(ARGV[1])
    local now = ARGV[2]

    if redis.call("EXISTS", key) == 0 then
      redis.call("HSET", key,
        "o", price,
        "h", price,
        "l", price,
        "c", price,
        "u", now
      )
      redis.call("EXPIRE", key, 900)
    else
      redis.call("HSET", key,
        "h", math.max(price, tonumber(redis.call("HGET", key, "h"))),
        "l",  math.min(price, tonumber(redis.call("HGET", key, "l"))),
        "c", price,
        "u", now
      )
    end
    return 1
  LUA

  # Atomically upsert a candle in a sorted set (DB 0).
  # On first tick for a score: creates candle with o=h=l=c=price, trims to max_candles.
  # On subsequent ticks: updates h=max, l=min, c=price (open preserved).
  LUA_UPSERT_CANDLE = <<~LUA
    local key = KEYS[1]
    local score = tonumber(ARGV[1])
    local price = tonumber(ARGV[2])
    local max_candles = tonumber(ARGV[3])

    local existing = redis.call('ZRANGEBYSCORE', key, score, score)

    if #existing == 0 then
      local member = string.format('{"o":%.4f,"h":%.4f,"l":%.4f,"c":%.4f}', price, price, price, price)
      redis.call('ZADD', key, score, member)
      redis.call('ZREMRANGEBYRANK', key, 0, -(max_candles + 1))
    else
      local data = cjson.decode(existing[1])
      redis.call('ZREM', key, existing[1])
      data.h = math.max(data.h, price)
      data.l = math.min(data.l, price)
      data.c = price
      local new_member = string.format('{"o":%.4f,"h":%.4f,"l":%.4f,"c":%.4f}', data.o, data.h, data.l, data.c)
      redis.call('ZADD', key, score, new_member)
    end
    return 1
  LUA

  # Processes a batch of ticks, updating LTP, candle sorted sets (DB 0), and candle hashes (DB 2).
  # When recovery: true, only updates candle hashes on DB 2 — skips LTP and sorted set writes
  # to avoid overwriting current data with stale prices from pending (unacked) entries.
  def self.process_batch(ticks, recovery: false)
    return if ticks.empty?

    unless recovery
      ltp_expiry = 1.hour.to_i
      today_score = Time.zone.today.beginning_of_day.to_i

      TradeEqt.redis.pipelined do |pipe|
        ticks.each do |data, instrument_id|
          next unless instrument_id
          price = data["last_price"].to_f
          bucket_5m = (data["ts"].to_i / 300) * 300
          bucket_15m = (data["ts"].to_i / 900) * 900

          pipe.setex("ltp:#{instrument_id}", ltp_expiry, data["last_price"])
          pipe.eval(LUA_UPSERT_CANDLE, keys: [ "candles:5minute:#{instrument_id}" ], argv: [ bucket_5m, price, MAX_CANDLES ])
          pipe.eval(LUA_UPSERT_CANDLE, keys: [ "candles:15minute:#{instrument_id}" ], argv: [ bucket_15m, price, MAX_CANDLES ])
          pipe.eval(LUA_UPSERT_CANDLE, keys: [ "candles:day:#{instrument_id}" ], argv: [ today_score, price, MAX_CANDLES ])
        end
      end
    end

    TradeEqt.redis_stream.pipelined do |pipe|
      ticks.each do |data, instrument_id|
        next unless instrument_id
        price = data["last_price"].to_f
        bucket = (data["ts"].to_i / 300) * 300
        key = "candle:5m:#{instrument_id}:#{bucket}"

        pipe.eval(LUA_CANDLE_UPDATE, keys: [ key ], argv: [ price, data["ts"].to_i ])
      end
    end
  end
end
