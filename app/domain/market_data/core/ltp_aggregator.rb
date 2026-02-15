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

  def self.process(data, instrument_id)
    price = data["last_price"].to_f
    set_ltp(instrument_id, price)

    ts = Time.at(data["ts"].to_i)
    set_ohlc(instrument_id, price, ts)
  end

  def self.set_ltp(instrument_id, price)
    # Keeping LTP expiry 7.hours as for some instruments in upper or lower circuit don't receive LTP frequently
    # In worst case no LTP at all till session end.
    TradeEqt.redis.setex("ltp:#{instrument_id}", 7.hours.to_i, price)
  end

  def self.set_ohlc(instrument_id, price, ts)
    bucket = (ts.to_i / 300) * 300

    key = "candle:5m:#{instrument_id}:#{bucket}"

    TradeEqt.redis_stream.eval(
      LUA_CANDLE_UPDATE,
      keys: [ key ],
      argv: [ price, Time.zone.now.to_i ]
    )
  end
end
