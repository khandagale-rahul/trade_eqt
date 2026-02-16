class MarketData::Maintenance::TrimTickStreamJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :market_data
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 10.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform
    unless TradingDay.open?
      job_logger.warn "Market is closed today"
      return
    end

    log_job_start
    start_time = Time.zone.now

    max_length = 500_000
    job_logger.info({ message: "Trimming tick stream", max_length: max_length })

    entries_before = TradeEqt.redis_stream.xlen("stream:ticks")

    trimmed = TradeEqt.redis_stream.xtrim(
      "stream:ticks",
      max_length,
      approximate: true
    )

    entries_after = TradeEqt.redis_stream.xlen("stream:ticks")

    job_logger.info({ message: "Trimmed tick stream", entries_before: entries_before, entries_after: entries_after, trimmed_count: trimmed })

    log_job_end(start_time: start_time, entries_trimmed: trimmed)
  rescue => e
    log_job_error(e)
    raise
  end

  # All instances of this job are the same (no arguments)
  def self.lock_args_method
    []
  end
end
