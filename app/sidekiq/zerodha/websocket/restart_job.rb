class Zerodha::Websocket::RestartJob
  include Sidekiq::Job

  queue_as :default
  sidekiq_options backtrace: true

  def perform(options)
    @redis_connection = Redis.new(
                          url: ENV.fetch("REDIS_WS_URL", "redis://localhost:6379/1")
                        )

    @redis_connection.set("zerodha:ws#{options['batch']}:command", "restart")
  end
end
