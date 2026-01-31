# frozen_string_literal: true

# Cron job to rotate Sidekiq job log files
class SidekiqLogs::RotateJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :default
  sidekiq_options backtrace: true

  def perform
    unless TradingDay.open?
      job_logger.warn "Market is closed today"
      return
    end

    log_job_start
    start_time = Time.now

    job_logger.info({ message: "Starting log rotation for all Sidekiq jobs" })

    SidekiqLogs::RotationService.rotate_all

    log_job_end(start_time: start_time)
  rescue => e
    log_job_error(e)
    raise
  end
end
