class MarketData::Timeframe::Flush5mJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :market_data
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 4.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform
    # Strategies::ScheduleExecutionJob.perform_async

    time = Time.zone.now
    unless TradingDay.active?(time: time, end_time: time.change(hour: 15, min: 31))
      job_logger.warn "Market session is closed"
      return
    end

    log_job_start
    start_time = Time.zone.now

    bucket = (1.minute.ago.to_i / 300) * 300
    pattern = "candle:5m:*:#{bucket}"

    job_logger.info({ message: "Flushing candles from Redis", bucket: Time.at(bucket), pattern: pattern })

    keys = TradeEqt.redis_stream.scan_each(match: pattern).to_a
    job_logger.info({ message: "Found Redis keys", key_count: keys.size })

    total_flushed = 0
    timestamp = Time.zone.at(bucket)

    keys.each_slice(500) do |batch_keys|
      results = TradeEqt.redis_stream.pipelined do |pipe|
        batch_keys.each { |key| pipe.hgetall(key) }
      end

      candles = batch_keys.zip(results).filter_map do |key, data|
        next if data.empty?

        {
          instrument_id: key.split(":")[2].to_i,
          interval: Instruments::HistoricalCandle.intervals["5minute"],
          timestamp: timestamp,
          open: data["o"],
          high: data["h"],
          low: data["l"],
          close: data["c"],
          created_at: timestamp,
          updated_at: Time.current
        }
      end

      if candles.any?
        Instruments::HistoricalCandle.upsert_all(
          candles,
          unique_by: [ :instrument_id, :interval, :timestamp ]
        )
        total_flushed += candles.size
      end
    end

    if total_flushed > 0
      job_logger.info({ message: "Flushed candles to database", candle_count: total_flushed })
    else
      job_logger.info({ message: "No candles to flush" })
    end

    # Chain aggregation jobs
    trigger_aggregation_jobs

    log_job_end(start_time: start_time, candles_flushed: total_flushed)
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
    current_time = Time.zone.now

    threads = [
      Thread.new { MarketData::Timeframe::BuildDailyJob.new.perform },
      Thread.new { MarketData::Timeframe::Build15mJob.new.perform }
    ]
    threads.each(&:join)

    Strategies::ScheduleExecutionJob.perform_async

    if current_time.min == 0
      MarketData::SyncHistoricalCandleJob.perform_in(1.minutes, { from_timestamp: Time.zone.now.change(hour: 9, min: 15).to_s }.stringify_keys)
    end
  end
end
