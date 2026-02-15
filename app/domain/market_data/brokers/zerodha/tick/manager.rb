class MarketData::Brokers::Zerodha::Tick::Manager
  def self.call(binary_data, time = Time.zone.now)
    new(binary_data, time).call
  end

  def initialize(binary_data, time)
    @binary_data = binary_data
    @time = time
  end

  def call
    ticks = MarketData::Brokers::Zerodha::Tick::Parser.call(@binary_data)

    MarketData::Core::StreamProducer.publish_batch(normalize_ticks(ticks)) if ticks.present?
  end

  def normalize_ticks(ticks)
    ticks.map do |tick|
      {
        broker: :zerodha,
        instrument_token: tick[:instrument_token],
        last_price: tick[:last_price],
        mode: tick[:mode],
        ts: @time.to_i
      }
    end
  end
end
