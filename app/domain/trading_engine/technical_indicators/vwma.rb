module TradingEngine
  module TechnicalIndicators
    class Vwma < Base
      ARGUMENT_LIST = [
        { name: :interval, type: :string },
        { name: :period, type: :integer }
      ].freeze

      def self.compute_dependency(fn_name, parameters, dependencies)
        interval, period = parameters[0], parameters[1]
        key = [ fn_name, interval ]
        dependencies[key] ||= 0
        dependencies[key] = [ dependencies[key], period - 1 ].max
      end

      def self.editor_metadata
        { label: "vwma", snippet: "vwma('${1|day,5minute,15minute|}', ${2:20})",
          documentation: "Volume-Weighted Moving Average over the given period (e.g. vwma('day', 20))" }
      end

      def value(interval, period)
        interval = normalize_interval(interval)
        period   = Integer(period)
        raise ArgumentError, "period must be >= 1" if period < 1

        cache_fetch("vwma:#{interval}:#{period}") do
          all_candles = candles(interval)
          raise IndexError, "Insufficient candles for VWMA(#{period}): need #{period}, got #{all_candles.size}" if all_candles.size < period

          window      = all_candles.first(period)
          numerator   = window.sum { |c| c["close"] * c["volume"] }
          denominator = window.sum { |c| c["volume"] }
          raise ArgumentError, "total volume is zero" if denominator == 0
          numerator / denominator.to_f
        end
      end
    end
  end
end
