class Zerodha::Websocket::Tick::Aggregator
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
      redis.call("EXPIRE", key, 300)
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

  def self.process(data)
    instrument = data["instrument_token"]
    price = data["last_price"].to_f
    ts = Time.at(data["ts"].to_i)
    bucket = ts.beginning_of_minute.to_i

    key = "zerodha_candle:1m:#{instrument}:#{bucket}"

    TradeEqt.redis.eval(
      LUA_CANDLE_UPDATE,
      keys: [ key ],
      argv: [ price, Time.now.to_i ]
    )
  end
end
