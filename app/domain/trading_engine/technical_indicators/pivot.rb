module TradingEngine
  module TechnicalIndicators
    class Pivot < Base
      ARGUMENT_LIST = [
        { name: :interval, type: :string }
      ].freeze

      def self.compute_dependency(fn_name, parameters, dependencies)
        return unless parameters[0]

        key = [ fn_name, parameters[0] ]
        dependencies[key] ||= 0
        dependencies[key] = [ dependencies[key], 1 ].max
      end

      def self.editor_metadata
        { label: "pivot", snippet: "pivot('${1|day,5minute,15minute|}')",
          documentation: "Classic Pivot Point — (High + Low + Close) / 3 of the previous candle. E.g. ltp() > pivot('day') is bullish bias." }
      end

      def value(interval)
        interval = normalize_interval(interval)

        cache_fetch("pivot:#{interval}") do
          compute_pivot(candle_at(interval, 1))
        end
      end

      private

      def compute_pivot(candle)
        (candle["high"] + candle["low"] + candle["close"]) / 3.0
      end
    end
  end
end
