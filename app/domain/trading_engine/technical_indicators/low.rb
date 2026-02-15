module TradingEngine
  module TechnicalIndicators
    class Low < Base
      def value(interval, candle_number = 0)
        interval = normalize_interval(interval)
        offset   = normalize_offset(candle_number)

        cache_fetch("low:#{interval}:#{offset}") do
          candle_at(interval, offset)["low"]
        end
      end
    end
  end
end
