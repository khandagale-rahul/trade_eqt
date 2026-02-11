class Zerodha::CandleFlushJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :default
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 4.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform
    unless TradingDay.active?
      job_logger.warn "Market session is closed"
      return
    end

    log_job_start
    start_time = Time.zone.now

    bucket = (1.minute.ago.to_i / 300) * 300
    pattern = "zerodha_candle:5m:*:#{bucket}"

    job_logger.info({ message: "Flushing candles from Redis", bucket: Time.at(bucket), pattern: pattern })

    keys = TradeEqt.redis.scan_each(match: pattern).to_a
    job_logger.info({ message: "Found Redis keys", key_count: keys.size })

    mapping = Instruments::Broker.zerodha.pluck(:token, :instrument_id).to_h

    candles = []
    keys.each do |key|
      instrument = key.split(":")[2]
      data = TradeEqt.redis.hgetall(key)
      next unless mapping.key?(instrument)

      candles << {
        instrument_id: mapping[instrument],
        interval: Instruments::HistoricalCandle.intervals["5minute"],
        timestamp: Time.at(bucket),
        open: data["o"],
        high: data["h"],
        low: data["l"],
        close: data["c"],
        created_at: Time.current,
        updated_at: Time.current
      }
    end

    if candles.any?
      Instruments::HistoricalCandle.upsert_all(
        candles,
        unique_by: [ :instrument_id, :interval, :timestamp ]
      )
      job_logger.info({ message: "Flushed candles to database", candle_count: candles.size })
    else
      job_logger.info({ message: "No candles to flush" })
    end

    # Chain aggregation jobs
    trigger_aggregation_jobs

    log_job_end(start_time: start_time, candles_flushed: candles.size)
  rescue => e
    log_job_error(e)
    raise
  end

  # All instances of this job are the same (no arguments)
  def self.lock_args_method
    []
  end

  private

  def trigger_aggregation_jobs
    # Always update day candle
    Zerodha::AggregateDayCandleJob.perform_async

    # Only create 15-minute candle at 15-minute boundaries (0, 15, 30, 45)
    if Time.current.min % 15 == 0
      Zerodha::Aggregate15MinuteCandleJob.perform_async
    end

    # sync historical candles for data correction for wrong/missed candles every hour
    if Time.current.min == 0
      Zerodha::SyncHistoricalCandleJob.perform_in(1.minutes, { from_timestamp: Time.zone.now.change(hour: 9, min: 15).to_s }.stringify_keys)
    end
  end
end
