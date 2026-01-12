class Zerodha::Websocket::StartJob
  include Sidekiq::Job

  def perform(*args)
    @redis_connection = Redis.new(
                          url: ENV.fetch("REDIS_WS_URL", "redis://localhost:6379/1")
                        )

    @redis_connection.set("zerodha:ws:command", "start")
  end
end
