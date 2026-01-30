class Zerodha::Websocket::RestartJob
  include Sidekiq::Job

  queue_as :default
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 1.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform(options)
    @redis_connection = Redis.new(
                          url: ENV.fetch("REDIS_WS_URL", "redis://localhost:6379/1")
                        )

    @redis_connection.set("zerodha:ws#{options['batch']}:command", "restart")
  end

  # Only the batch number determines uniqueness
  def self.lock_args_method(options)
    [ options["batch"] ]
  end
end
