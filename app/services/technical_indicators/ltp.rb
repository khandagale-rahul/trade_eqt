module TechnicalIndicators
  class Ltp < Base
    MARKET_OPEN_TIME = { hour: 9, min: 15 }.freeze
    MARKET_CLOSE_TIME = { hour: 15, min: 30 }.freeze

    def value
      if is_market_open?
        fetch_ltp_from_redis
      else
        last_close_price
      end
    end

    private

      def market_hours
        now = Time.now
        @market_hours ||= [ now.change(MARKET_OPEN_TIME), now.change(MARKET_CLOSE_TIME) ]
      end

      def is_market_open?
        return false unless Time.now.strftime("%A").in?(%w[Monday Tuesday Wednesday Thursday Friday])

        market_open, market_close = market_hours
        Time.now.between?(market_open, market_close)
      end

      def fetch_ltp_from_redis
        pattern = "zerodha_candle:5m:#{instrument_id}:*"
        keys = TradeEqt.redis.scan_each(match: pattern).to_a

        TradeEqt.redis.hgetall(keys[-1])["c"].to_f if keys.any?
      rescue Redis::BaseError => e
        Rails.logger.error("[LTP] Redis fetch failed for #{exchange_token}: #{e.message}")
        Sentry.capture_exception(e) if defined?(Sentry)
        last_close_price || 0.0
      end

      def last_close_price
        close_instance = TechnicalIndicators::Close.new(instrument_id: instrument_id, data: data, context: context)
        close_instance.value("day", 0)
      end
  end
end
