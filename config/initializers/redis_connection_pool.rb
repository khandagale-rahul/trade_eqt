module TradeEqt
  class << self
    private

    def fetch_redis_url(env_key:, credentials_key:, default:)
      ENV[env_key].presence ||
        Rails.application.credentials.dig(:redis, credentials_key) ||
        default
    end
  end

  # db-0: App-level -> caching, LTP
  def self.redis
    @redis ||= ConnectionPool::Wrapper.new(size: 10, timeout: 3) do
      Redis.new(
        url: fetch_redis_url(
          env_key: "REDIS_URL",
          credentials_key: :app,
          default: "redis://localhost:6379/0"
        ),
        reconnect_attempts: 3,
        reconnect_delay: 0.5
      )
    end
  end

  # db-1 (stream-local): Tick streams + aggregation
  def self.redis_stream
    @redis_stream ||= ConnectionPool::Wrapper.new(size: 5, timeout: 3) do
      Redis.new(
        url: fetch_redis_url(
          env_key: "REDIS_STREAM_URL",
          credentials_key: :stream,
          default: "redis://localhost:6379/1"
        ),
        reconnect_attempts: 3,
        reconnect_delay: 0.5
      )
    end
  end

  # db-2: websocket-coordination
  def self.redis_ws
    @redis_ws ||= ConnectionPool::Wrapper.new(size: 3, timeout: 3) do
      Redis.new(
        url: fetch_redis_url(
          env_key: "REDIS_WS_URL",
          credentials_key: :ws,
          default: "redis://localhost:6379/2"
        ),
        reconnect_attempts: 3,
        reconnect_delay: 0.5
      )
    end
  end
end
