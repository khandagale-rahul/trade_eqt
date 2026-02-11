class Zerodha::Websocket::RestartJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :default
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 1.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform(options)
    unless TradingDay.open?
      job_logger.warn "Market is closed today"
      return
    end

    log_job_start(batch: options["batch"])
    start_time = Time.zone.now

    @redis_connection = Redis.new(
                          url: ENV.fetch("REDIS_WS_URL", "redis://localhost:6379/1")
                        )

    batch = options["batch"]
    job_logger.info({ message: "Dispatching restart command to WebSocket process", batch: batch })

    @redis_connection.set("zerodha:ws#{batch}:command", "restart")

    log_job_end(start_time: start_time, batch: batch)
  rescue => e
    log_job_error(e, batch: options["batch"])
    raise
  end

  # Only the batch number determines uniqueness
  def self.lock_args_method(options)
    [ options["batch"] ]
  end
end
