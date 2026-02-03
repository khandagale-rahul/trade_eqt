class Zerodha::Websocket::Tick::StreamConsumer
  include ServiceLoggable

  GROUP = "candle_group"
  CONSUMER = "agg_#{Socket.gethostname}"

  def initialize
    @service_name = "tick_stream_consumer"
  end

  def self.start
    new.start
  end

  def start
    log_service_start(consumer: CONSUMER, group: GROUP)

    mapping = Instruments::Broker.zerodha.pluck(:token, :instrument_id).to_h
    log_info "Loaded instrument mappings", count: mapping.size

    messages_processed = 0
    last_log_time = Time.now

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
          messages_processed += 1
        end
      end

      # Log stats every 60 seconds
      if Time.now - last_log_time >= 60
        log_info "Processing stats", messages_processed: messages_processed
        messages_processed = 0
        last_log_time = Time.now
      end
    end
  rescue => e
    log_service_error(e)
    raise
  end
end
