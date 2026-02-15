module TradingEngine
  module TechnicalIndicators
    class Open < Base
      def value(interval, candle_number = 0)
        interval = normalize_interval(interval)
        offset   = normalize_offset(candle_number)

        cache_fetch("open:#{interval}:#{offset}") do
          candle_at(interval, offset)["open"]
        end
      end
    end
  end
end
