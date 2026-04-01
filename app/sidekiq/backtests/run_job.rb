# frozen_string_literal: true

class Backtests::RunJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :backtests
  # No auto-retry: a partially run backtest with inserted trades must not be
  # retried without first cleaning up existing trade records.
  sidekiq_options backtrace: true, retry: 0

  def perform(backtest_id)
    log_job_start(backtest_id: backtest_id)
    start_time = Time.zone.now

    backtest = Backtest.find(backtest_id)

    if backtest.completed? || backtest.running?
      job_logger.info({ message: "Skipping — backtest already #{backtest.status}", backtest_id: backtest_id })
      return
    end

    job_logger.info({ message: "Starting backtest run", backtest_id: backtest_id, name: backtest.name })
    Backtests::RunnerService.call(backtest: backtest)

    log_job_end(start_time: start_time, backtest_id: backtest_id)
  rescue => e
    log_job_error(e, backtest_id: backtest_id)
    raise
  end
end
