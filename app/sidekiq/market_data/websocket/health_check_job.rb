class MarketData::Websocket::HealthCheckJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :market_data
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 1.minute.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform
    unless TradingDay.active?
      job_logger.warn "WebSocket processes should not be running (trading session inactive)"
      return
    end

    log_job_start
    start_time = Time.zone.now

    @redis_connection = TradeEqt.redis_ws

    job_logger.info({ message: "WebSocket processes should be running, checking health" })
    unhealthy_batches = 0

    [ 1, 2 ].each do |batch|
      last_heartbeat = @redis_connection.get("zerodha:ws#{batch}:heartbeat").to_i
      heartbeat_age = Time.zone.now.to_i - last_heartbeat

      job_logger.info({ message: "Checked heartbeat", batch: batch, heartbeat_age_seconds: heartbeat_age })

      if heartbeat_missed?(batch)
        job_logger.warn({ message: "Heartbeat missed, restarting", batch: batch, heartbeat_age_seconds: heartbeat_age })
        @redis_connection.set("zerodha:ws#{batch}:command:description", "Restarted from Health-Check")
        MarketData::Websocket::RestartJob.perform_async({ batch: batch }.stringify_keys)
        unhealthy_batches += 1
      end
    end

    # Schedule a mid-interval check 30s from now to reduce the detection gap.
    # Cron fires every 60s; this gives us ~30s effective check interval.
    # The until_executed lock on the cron-triggered run will have released by then.
    self.class.perform_in(30)

    log_job_end(start_time: start_time, unhealthy_batches: unhealthy_batches)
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
