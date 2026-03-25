class Backtests::RunJob
  include Sidekiq::Job
  include JobLoggable

  sidekiq_options queue: "default",
                  backtrace: true,
                  lock: :until_executed,
                  lock_timeout: 30.minutes.to_i

  def perform(backtest_id)
    log_job_start(backtest_id: backtest_id)
    start_time = Time.current

    TradingEngine::Backtesting::Runner.call(backtest: Backtest.find(backtest_id))

    log_job_end(start_time: start_time, backtest_id: backtest_id)
  rescue => e
    log_job_error(e, backtest_id: backtest_id)
    raise
  end

  def self.lock_args_method(backtest_id)
    [ backtest_id ]
  end
end
