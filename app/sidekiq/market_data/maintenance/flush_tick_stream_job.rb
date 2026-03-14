class MarketData::Maintenance::FlushTickStreamJob
  include Sidekiq::Job
  include JobLoggable

  STREAM_KEY = "stream:ticks"

  queue_as :market_data
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 10.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform
    log_job_start
    start_time = Time.zone.now

    entries_before = TradeEqt.redis_stream.xlen(STREAM_KEY)

    if entries_before.zero?
      job_logger.info "Stream already empty, skipping flush"
      log_job_end(start_time: start_time, entries_flushed: 0)
      return
    end

    trimmed = TradeEqt.redis_stream.xtrim(STREAM_KEY, 0)

    job_logger.info({ message: "Flushed tick stream", entries_before: entries_before, entries_flushed: trimmed })
    log_job_end(start_time: start_time, entries_flushed: trimmed)
  rescue => e
    log_job_error(e)
    raise
  end

  def self.lock_args_method
    []
  end
end
