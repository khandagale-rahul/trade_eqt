class Zerodha::Websocket::HealthCheckJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :default
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 1.minute.to_i,
                  on_conflict: { client: :log, server: :reject }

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

    if TradingDay.active?
      job_logger.info({ message: "WebSocket processes should be running, checking health" })
      unhealthy_batches = 0

      [ 1, 2 ].each do |batch|
        last_heartbeat = @redis_connection.get("zerodha:ws#{batch}:heartbeat").to_i
        heartbeat_age = Time.zone.now.to_i - last_heartbeat

        job_logger.info({ message: "Checked heartbeat", batch: batch, heartbeat_age_seconds: heartbeat_age })

        if heartbeat_missed?(batch)
          job_logger.warn({ message: "Heartbeat missed, restarting", batch: batch, heartbeat_age_seconds: heartbeat_age })
          @redis_connection.set("zerodha:ws#{batch}:command:description", "Restarted from Health-Check")
          Zerodha::Websocket::RestartJob.perform_async({ batch: batch }.stringify_keys)
          unhealthy_batches += 1
        end
      end

      log_job_end(start_time: start_time, unhealthy_batches: unhealthy_batches)
    else
      job_logger.info({ message: "WebSocket processes should not be running (trading session inactive)" })
      log_job_end(start_time: start_time)
    end
  rescue => e
    log_job_error(e)
    raise
  end

  # Define that all instances of this job are the same (no arguments to differentiate)
  def self.lock_args_method
    []
  end

  private

  def heartbeat_missed?(batch)
    last = @redis_connection.get("zerodha:ws#{batch}:heartbeat").to_i

    (Time.zone.now.to_i - last) > 10
  end
end
