module TradingEngine
  module TechnicalIndicators
    class Atr < Base
      ARGUMENT_LIST = [
        { name: :interval, type: :string },
        { name: :period, type: :integer }
      ].freeze

      def self.compute_dependency(fn_name, parameters, dependencies)
        interval, period = parameters[0], parameters[1]
        key = [ fn_name, interval ]
        dependencies[key] ||= 0
        dependencies[key] = [ dependencies[key], period ].max
      end

      def self.editor_metadata
        { label: "atr", snippet: "atr('${1|day,5minute,15minute|}', ${2:14})",
          documentation: "Average True Range over the given period (e.g. atr('day', 14))" }
      end

      def value(interval, period = 14)
        interval = normalize_interval(interval)
        period   = Integer(period)
        raise ArgumentError, "period must be >= 1" if period < 1

        cache_fetch("atr:#{interval}:#{period}") do
          compute_atr(interval, period)
        end
      end

      private

      def compute_atr(interval, period)
        required    = period + 1
        all_candles = candles(interval)
        raise IndexError, "Insufficient candles for ATR(#{period}): need #{required}, got #{all_candles.size}" if all_candles.size < required

        total_tr = (0...period).sum do |i|
          high       = all_candles[i]["high"]
          low        = all_candles[i]["low"]
          prev_close = all_candles[i + 1]["close"]
          [ high - low, (high - prev_close).abs, (low - prev_close).abs ].max
        end

        total_tr / period.to_f
      end
    end
  end
end
