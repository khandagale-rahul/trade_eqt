module TradingEngine
  module TechnicalIndicators
    class Volume < Base
      ARGUMENT_LIST = [
        { name: :interval, type: :string },
        { name: :candle_number, type: :integer, optional: true }
      ].freeze

      def self.editor_metadata
        { label: "volume", snippet: "volume('${1|day,5minute,15minute|}', ${2:0})",
          documentation: "Volume of candle at given interval and offset (e.g. volume('day', 1))" }
      end

      def value(interval, candle_number = 0)
        interval = normalize_interval(interval)
        offset   = normalize_offset(candle_number)

        cache_fetch("volume:#{interval}:#{offset}") do
          candle_at(interval, offset)["volume"]
        end
      end
    end
  end
end
