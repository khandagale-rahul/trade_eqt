class Zerodha::Websocket::HealthCheckJob
  include Sidekiq::Job

  def perform(*args)
    @redis_connection = Redis.new(
                          url: ENV.fetch("REDIS_WS_URL", "redis://localhost:6379/1")
                        )
    if should_be_running? && heartbeat_missed?
      @redis_connection.set("zerodha:ws:command:description", "Restarted from Health-Check")
      Zerodha::Websocket::RestartJob.perform_async
    end
  end

  private

  def should_be_running?
    TradingSession.active?
  end

  def heartbeat_missed?
    last = @redis_connection.get("zerodha:ws:heartbeat").to_i

    (Time.now.to_i - last) > 10
  end
end
