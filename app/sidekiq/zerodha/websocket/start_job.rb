class Zerodha::Websocket::StartJob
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
    start_time = Time.zone.now

    @redis_connection = Redis.new(
                          url: ENV.fetch("REDIS_WS_URL", "redis://localhost:6379/1")
                        )

    job_logger.info({ message: "Dispatching start commands to WebSocket processes" })

    [ 1, 2 ].each do |batch|
      @redis_connection.set("zerodha:ws#{batch}:command", "start")
      job_logger.info({ message: "Sent start command", batch: batch })
    end

    log_job_end(start_time: start_time, batches_started: 2)
  rescue => e
    log_job_error(e)
    raise
  end
end
