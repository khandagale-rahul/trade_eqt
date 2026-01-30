class Zerodha::Websocket::HealthCheckJob
  include Sidekiq::Job

  queue_as :default
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 1.minute.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform
    @redis_connection = Redis.new(
                          url: ENV.fetch("REDIS_WS_URL", "redis://localhost:6379/1")
                        )

    if should_be_running?
      [ 1, 2 ].each do |batch|
        if heartbeat_missed?(batch)
          @redis_connection.set("zerodha:ws#{batch}:command:description", "Restarted from Health-Check")
          Zerodha::Websocket::RestartJob.perform_async({ batch: batch }.stringify_keys)
        end
      end
    end
  end

  # Define that all instances of this job are the same (no arguments to differentiate)
  def self.lock_args_method
    []
  end

  private

  def should_be_running?
    TradingSession.active?
  end

  def heartbeat_missed?(batch)
    last = @redis_connection.get("zerodha:ws#{batch}:heartbeat").to_i

    (Time.now.to_i - last) > 10
  end
end
