module TradingEngine
  module TechnicalIndicators
    class High < Base
      def value(interval, candle_number = 0)
        interval = normalize_interval(interval)
        offset   = normalize_offset(candle_number)

        cache_fetch("high:#{interval}:#{offset}") do
          candle_at(interval, offset)["high"]
        end
      end
    end
  end
end
