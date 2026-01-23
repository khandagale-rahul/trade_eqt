class Zerodha::Websocket::StartJob
  include Sidekiq::Job

  def perform(*args)
    @redis_connection = Redis.new(
                          url: ENV.fetch("REDIS_WS_URL", "redis://localhost:6379/1")
                        )

    [ 1, 2 ].each do |batch|
      @redis_connection.set("zerodha:ws#{batch}:command", "start")
    end
  end
end
