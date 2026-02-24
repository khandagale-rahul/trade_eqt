module TradingEngine
  module TechnicalIndicators
    class Low < Base
      ARGUMENT_LIST = [
        { name: :interval, type: :string },
        { name: :candle_number, type: :integer, optional: true }
      ].freeze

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
