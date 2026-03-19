class MarketData::Core::StreamConsumer
  include ServiceLoggable

  GROUP = "candle_group"
  CONSUMER = "agg_#{Socket.gethostname}"
  MAPPING_REFRESH_INTERVAL = 1.hour

  def initialize
    @service_name = "tick_stream_consumer"
    @candle_builder = MarketData::Core::CandleBuilder.new
  end

  def self.start
    new.start
  end

  def start
    log_service_start(consumer: CONSUMER, group: GROUP)

    @mapping = token_instrument_mapping
    @mapping_refreshed_at = Time.zone.now
    log_info "Loaded instrument mappings", count: @mapping.size

    recover_pending_entries

    MarketData::SeedCandleCacheJob.perform_async
    log_info "Enqueued SeedCandleCacheJob to backfill Redis candle cache"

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
        @candle_builder.process_batch(ticks)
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

  # On startup, reprocess any entries that were read but not ACKed (e.g. crash during previous run).
  # Uses "0" as the start ID to read pending entries for this consumer.
  def recover_pending_entries
    recovered = 0

    loop do
      entries = TradeEqt.redis_stream.xreadgroup(
        GROUP,
        CONSUMER,
        "stream:ticks",
        "0",
        count: 1000
      )

      break unless entries

      has_messages = false
      entries.each do |_stream, messages|
        break if messages.empty?
        has_messages = true

        ack_ids = []
        ticks = []

        messages.each do |id, data|
          instrument_id = @mapping.dig(data["broker"], data["instrument_token"])
          ticks << [ data, instrument_id ]
          ack_ids << id
          recovered += 1
        end

        MarketData::Core::LtpAggregator.process_batch(ticks)
        @candle_builder.process_batch(ticks, warmup_only: true)
        TradeEqt.redis_stream.xack("stream:ticks", GROUP, *ack_ids) if ack_ids.any?
      end

      break unless has_messages
    end

    log_info "Recovered pending entries", count: recovered if recovered > 0
  end

  def token_instrument_mapping
    {
      zerodha: Instrument.where.not(zerodha_token: nil).pluck(:zerodha_token, :id).to_h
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

    is_active = TradingDay.active?(time: current_date)
    TradeEqt.redis.setex("is_active_trading_day:#{current_date.beginning_of_day.to_i}", 5.minutes.to_i, is_active.to_s)

    is_active
  end
end
