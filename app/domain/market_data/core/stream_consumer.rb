class MarketData::Core::StreamConsumer
  include ServiceLoggable

  GROUP = "candle_group"
  CONSUMER = "agg_#{Socket.gethostname}"
  MAPPING_REFRESH_INTERVAL = 1.hour

  def initialize
    @service_name = "tick_stream_consumer"
  end

  def self.start
    new.start
  end

  def start
    log_service_start(consumer: CONSUMER, group: GROUP)

    @mapping = token_instrument_mapping
    @mapping_refreshed_at = Time.zone.now
    log_info "Loaded instrument mappings", count: @mapping.size

    messages_processed = 0
    last_log_time = Time.zone.now

    loop do
      refresh_mapping_if_stale

      entries = TradeEqt.redis_stream.xreadgroup(
        GROUP,
        CONSUMER,
        "stream:ticks",
        ">",
        count: 1000,
        block: 2000
      )

      next unless entries

      entries.each do |_stream, messages|
        ack_ids = []
        ticks = []

        messages.each do |id, data|
          instrument_id = @mapping.dig(data["broker"], data["instrument_token"])
          ticks << [ data, instrument_id ]
          ack_ids << id
          messages_processed += 1
        end

        MarketData::Core::LtpAggregator.process_batch(ticks)
        TradeEqt.redis_stream.xack("stream:ticks", GROUP, *ack_ids) if ack_ids.any?
      end

      # Log stats every 60 seconds (only during active trading sessions)
      if Time.zone.now - last_log_time >= 60
        log_info "Processing stats", messages_processed: messages_processed if active_trading_session?
        messages_processed = 0
        last_log_time = Time.zone.now
      end
    end
  rescue => e
    log_service_error(e)
    raise
  end

  private

  def token_instrument_mapping
    {
      zerodha: Instruments::Broker.zerodha.pluck(:token, :instrument_id).to_h
    }.with_indifferent_access
  end

  def refresh_mapping_if_stale
    return unless Time.zone.now - @mapping_refreshed_at >= MAPPING_REFRESH_INTERVAL

    @mapping = token_instrument_mapping
    @mapping_refreshed_at = Time.zone.now
    log_info "Refreshed instrument mappings", count: @mapping.size
  end

  def active_trading_session?
    current_date = Time.zone.now

    cache = TradeEqt.redis.get("is_active_trading_day:#{current_date.beginning_of_day.to_i}")
    return cache == "true" if cache.present?

    is_active = TradingDay.active?(current_date)
    TradeEqt.redis.setex("is_active_trading_day:#{current_date.beginning_of_day.to_i}", 5.minutes.to_i, is_active.to_s)

    is_active
  end
end
