class Zerodha::Websocket::Tick::StreamConsumer
  GROUP = "candle_group"
  CONSUMER = "agg_#{Socket.gethostname}"

  def self.start
    loop do
      entries = TradeEqt.redis.xreadgroup(
        GROUP,
        CONSUMER,
        "stream:ticks",
        ">",
        count: 1000,
        block: 2000
      )

      next unless entries

      entries.each do |_stream, messages|
        messages.each do |id, data|
          Zerodha::Websocket::Tick::Aggregator.process(data)
          TradeEqt.redis.xack("stream:ticks", GROUP, id)
        end
      end
    end
  end
end
