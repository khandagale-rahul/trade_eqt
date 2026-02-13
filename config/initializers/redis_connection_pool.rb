module TradeEqt
  # db-0: App-level -> caching, LTP
  def self.redis
    @redis ||= ConnectionPool::Wrapper.new(size: 10, timeout: 3) do
      Redis.new(
        url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0")
      )
    end
  end

  # db-0 (stream-local): Tick streams + in-flight candle aggregation
  # On Instance C (Market Data Engine): points to local Redis via REDIS_STREAM_URL
  # On Instance A (Trading Engine) / dev / test: falls back to REDIS_URL (same Redis)
  def self.redis_stream
    @redis_stream ||= ConnectionPool::Wrapper.new(size: 5, timeout: 3) do
      Redis.new(
        url: ENV.fetch("REDIS_STREAM_URL") { ENV.fetch("REDIS_URL", "redis://localhost:6379/0") }
      )
    end
  end

  # db-1: Sidekiq -> jobs, cron, unique locks
  # Check config/initializers/sidekiq.rb

  # db-2: websocket-coordination -> commands, heartbeats, status
  def self.redis_ws
    @redis_ws ||= ConnectionPool::Wrapper.new(size: 3, timeout: 3) do
      Redis.new(
        url: ENV.fetch("REDIS_WS_URL", "redis://localhost:6379/2")
      )
    end
  end
end
