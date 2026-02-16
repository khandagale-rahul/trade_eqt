class MarketData::Timeframe::BuildDailyJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :market_data
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 4.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  MARKET_OPEN_HOUR = 9
  MARKET_OPEN_MINUTE = 15

  def perform
    log_job_start
    start_time = Time.zone.now

    today_open = Date.current.in_time_zone
    job_logger.info({ message: "Aggregating day candles", date: today_open.to_date })

    # Get all instruments with 5-minute candles today
    instrument_ids = Instruments::HistoricalCandle
      .where(interval: "5minute")
      .where("timestamp >= ?", today_open.change(hour: MARKET_OPEN_HOUR, min: MARKET_OPEN_MINUTE))
      .distinct
      .pluck(:instrument_id)

    job_logger.info({ message: "Found instruments to aggregate", instrument_count: instrument_ids.size })

    candles_to_upsert = aggregate_day_candles(instrument_ids, today_open)

    if candles_to_upsert.any?
      Instruments::HistoricalCandle.upsert_all(
        candles_to_upsert,
        unique_by: [ :instrument_id, :interval, :timestamp ]
      )
    end

    log_job_end(start_time: start_time, candles_created: candles_to_upsert.size)
  rescue => e
    log_job_error(e)
    raise
  end

  # All instances of this job are the same (no arguments)
  def self.lock_args_method
    []
  end

  private

  def aggregate_day_candles(instrument_ids, today_open)
    # Single query: get aggregates + first/last candle open/close per instrument
    aggregates = Instruments::HistoricalCandle
      .where(instrument_id: instrument_ids, interval: "5minute")
      .where("timestamp >= ?", today_open)
      .group(:instrument_id)
      .pluck(
        :instrument_id,
        Arel.sql("MAX(high)"),
        Arel.sql("MIN(low)"),
        Arel.sql("SUM(volume)"),
        Arel.sql("MIN(timestamp)"),
        Arel.sql("MAX(timestamp)")
      )

    return [] if aggregates.empty?

    # Collect first/last timestamps to fetch open/close prices in batch
    first_pairs = []
    last_pairs = []
    aggregates.each do |instrument_id, _, _, _, first_ts, last_ts|
      first_pairs << [ instrument_id, first_ts ]
      last_pairs << [ instrument_id, last_ts ] unless last_ts == first_ts
    end

    # Batch-fetch first candles (for open price)
    first_candles = fetch_candles_by_pairs(first_pairs)

    # Batch-fetch last candles (for close price), reuse first if same timestamp
    last_candles = last_pairs.any? ? fetch_candles_by_pairs(last_pairs) : {}
    first_candles.each do |key, candle|
      last_candles[key] ||= candle
    end

    now = Time.current
    day_interval = Instruments::HistoricalCandle.intervals["day"]
    day_timestamp = today_open.beginning_of_day
    created_at = today_open.change(hour: MARKET_OPEN_HOUR, min: MARKET_OPEN_MINUTE)

    aggregates.filter_map do |instrument_id, max_high, min_low, total_volume, first_ts, last_ts|
      first_candle = first_candles[[ instrument_id, first_ts ]]
      last_candle = last_candles[[ instrument_id, last_ts ]]
      next unless first_candle && last_candle

      {
        instrument_id: instrument_id,
        interval: day_interval,
        timestamp: day_timestamp,
        open: first_candle.open,
        high: max_high,
        low: min_low,
        close: last_candle.close,
        volume: total_volume,
        created_at: created_at,
        updated_at: now
      }
    end
  end

  def fetch_candles_by_pairs(pairs)
    return {} if pairs.empty?

    instrument_ids = pairs.map(&:first).uniq
    timestamps = pairs.map(&:last).uniq

    Instruments::HistoricalCandle
      .where(interval: "5minute", instrument_id: instrument_ids, timestamp: timestamps)
      .index_by { |c| [ c.instrument_id, c.timestamp ] }
  end
end
