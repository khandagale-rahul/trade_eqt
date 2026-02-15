module TradingEngine
  module TechnicalIndicators
    class Close < Base
      def value(interval, candle_number = 0)
        interval = normalize_interval(interval)
        offset   = normalize_offset(candle_number)

        cache_fetch("close:#{interval}:#{offset}") do
          candle_at(interval, offset)["close"]
        end
      end
    end
  end
end
