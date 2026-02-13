class Zerodha::Websocket::Tick::StreamProducer
  def self.publish_batch(ticks, default_time)
    TradeEqt.redis_stream.pipelined do |pipe|
      ticks.each do |tick|
        pipe.xadd(
          "stream:ticks",
          {
            instrument_token: tick[:instrument_token],
            last_price: tick[:last_price],
            mode: tick[:mode],
            ts: default_time.to_i
          }
        )
      end
    end
  end
end
