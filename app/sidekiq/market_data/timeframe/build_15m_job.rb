class MarketData::Timeframe::Build15mJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :market_data
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 5.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform
    log_job_start
    start_time = Time.zone.now

    # Calculate the 15-minute bucket that just completed
    bucket_end = Time.current.beginning_of_minute
    bucket_start = bucket_end - 15.minutes

    job_logger.info({ message: "Aggregating 15-minute candles", bucket_start: bucket_start, bucket_end: bucket_end })

    # The 3 5-minute timestamps that make up this 15-minute period
    five_min_timestamps = [
      bucket_start,
      bucket_start + 5.minutes,
      bucket_start + 10.minutes
    ]

    # Find instruments with all 3 5-minute candles
    instrument_ids = Instruments::HistoricalCandle
      .where(interval: "5minute", timestamp: five_min_timestamps)
      .group(:instrument_id)
      .having("COUNT(DISTINCT timestamp) = 3")
      .pluck(:instrument_id)

    if instrument_ids.empty?
      job_logger.info({ message: "No instruments with complete 5-minute candles", bucket_start: bucket_start })
      return
    end

    job_logger.info({ message: "Found instruments to aggregate", instrument_count: instrument_ids.size })

    all_candles = Instruments::HistoricalCandle
      .where(instrument_id: instrument_ids, interval: "5minute", timestamp: five_min_timestamps)
      .order(:instrument_id, :timestamp)
      .to_a
      .group_by(&:instrument_id)

    candles_to_insert = all_candles.filter_map do |instrument_id, candles|
      next if candles.size != 3

      {
        instrument_id: instrument_id,
        interval: Instruments::HistoricalCandle.intervals["15minute"],
        timestamp: bucket_start,
        open: candles.first.open,
        high: candles.map(&:high).max,
        low: candles.map(&:low).min,
        close: candles.last.close,
        volume: candles.sum(&:volume),
        created_at: bucket_start,
        updated_at: Time.current
      }
    end

    if candles_to_insert.any?
      Instruments::HistoricalCandle.upsert_all(
        candles_to_insert,
        unique_by: [ :instrument_id, :interval, :timestamp ]
      )
      job_logger.info({ message: "Upserted 15-minute candles", candle_count: candles_to_insert.size })
    end

    log_job_end(start_time: start_time, candles_created: candles_to_insert.size)
  rescue => e
    log_job_error(e)
    raise
  end

  # All instances of this job are the same (no arguments)
  def self.lock_args_method
    []
  end
end
