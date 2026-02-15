class MarketData::Core::StreamProducer
  def self.publish_batch(ticks)
    TradeEqt.redis_stream.pipelined do |pipe|
      ticks.each do |tick|
        pipe.xadd("stream:ticks", tick)
      end
    end
  end
end
