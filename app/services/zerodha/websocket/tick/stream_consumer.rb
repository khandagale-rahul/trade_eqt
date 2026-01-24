class Zerodha::Websocket::Tick::StreamConsumer
  GROUP = "candle_group"
  CONSUMER = "agg_#{Socket.gethostname}"

  def self.start
    mapping = Instruments::Broker.zerodha.pluck(:token, :instrument_id).to_h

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
          Zerodha::Websocket::Tick::Aggregator.process(data, mapping[data["instrument_token"]])
          TradeEqt.redis.xack("stream:ticks", GROUP, id)
        end
      end
    end
  end
end
