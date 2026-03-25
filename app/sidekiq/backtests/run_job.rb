class Backtests::RunJob
  include Sidekiq::Job
  include JobLoggable

  sidekiq_options queue: "default",
                  backtrace: true,
                  lock: :until_executed,
                  lock_timeout: 30.minutes.to_i

  def perform(backtest_id)
    backtest = Backtest.find(backtest_id)

    # Guard against Sidekiq retries cycling a backtest through running→failed
    # repeatedly. Once the runner reaches a terminal state the job is done;
    # the user must create a new backtest to re-run.
    if backtest.completed? || backtest.failed?
      log_job_end(start_time: Time.current, backtest_id: backtest_id, skipped: true)
      return
    end

    log_job_start(backtest_id: backtest_id)
    start_time = Time.current

    TradingEngine::Backtesting::Runner.call(backtest: backtest)

    log_job_end(start_time: start_time, backtest_id: backtest_id)
  rescue => e
    log_job_error(e, backtest_id: backtest_id)
    raise
  end

  def self.lock_args_method(backtest_id)
    [ backtest_id ]
  end
end
