class MarketData::Core::LtpAggregator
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

  def self.process_batch(ticks)
    return if ticks.empty?

    ltp_expiry = 7.hours.to_i # Some instruments have no ltp for extended periods, so we set a longer expiry to avoid premature deletion

    TradeEqt.redis.pipelined do |pipe|
      ticks.each do |data, instrument_id|
        next unless instrument_id
        pipe.setex("ltp:#{instrument_id}", ltp_expiry, data["last_price"])
      end
    end

    TradeEqt.redis_stream.pipelined do |pipe|
      ticks.each do |data, instrument_id|
        next unless instrument_id
        price = data["last_price"].to_f
        bucket = (data["ts"].to_i / 300) * 300
        key = "candle:5m:#{instrument_id}:#{bucket}"

        pipe.eval(LUA_CANDLE_UPDATE, keys: [ key ], argv: [ price, Time.at(data["ts"].to_i) ])
      end
    end
  end
end
