module TradingEngine
  module TechnicalIndicators
    class High < Base
      ARGUMENT_LIST = [
        { name: :interval, type: :string },
        { name: :candle_number, type: :integer, optional: true }
      ].freeze

      def self.editor_metadata
        { label: "high", snippet: "high('${1|day,5minute,15minute|}', ${2:0})",
          documentation: "High price of candle at given interval and offset" }
      end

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
