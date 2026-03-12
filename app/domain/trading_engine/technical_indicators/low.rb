module TradingEngine
  module TechnicalIndicators
    class Low < Base
      ARGUMENT_LIST = [
        { name: :interval, type: :string },
        { name: :candle_number, type: :integer, optional: true }
      ].freeze

      def self.editor_metadata
        { label: "low", snippet: "low('${1|day,5minute,15minute|}', ${2:0})",
          documentation: "Low price of candle at given interval and offset" }
      end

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
