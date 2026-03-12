module TradingEngine
  module TechnicalIndicators
    class Close < Base
      ARGUMENT_LIST = [
        { name: :interval, type: :string },
        { name: :candle_number, type: :integer, optional: true }
      ].freeze

      def self.editor_metadata
        { label: "close", snippet: "close('${1|day,5minute,15minute|}', ${2:0})",
          documentation: "Closing price of candle at given interval and offset" }
      end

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
