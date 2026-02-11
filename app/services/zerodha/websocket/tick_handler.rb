class Zerodha::Websocket::TickHandler
  def self.call(binary_data, time = Time.zone.now)
    new(binary_data, time).call
  end

  def initialize(binary_data, time)
    @binary_data = binary_data
    @time = time
  end

  def call
    ticks = Zerodha::Websocket::Tick::Parser.call(@binary_data)

    Zerodha::Websocket::Tick::StreamProducer.publish_batch(ticks, @time) if ticks.present?
  end
end
