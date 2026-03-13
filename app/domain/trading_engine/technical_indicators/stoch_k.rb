module TradingEngine
  module TechnicalIndicators
    class StochK < Base
      ARGUMENT_LIST = [
        { name: :interval, type: :string },
        { name: :period,   type: :integer }
      ].freeze

      def self.compute_dependency(fn_name, parameters, dependencies)
        interval, period = parameters[0], parameters[1]
        key = [ fn_name, interval ]
        dependencies[key] ||= 0
        dependencies[key] = [ dependencies[key], period - 1 ].max
      end

      def self.editor_metadata
        { label: "stoch_k", snippet: "stoch_k('${1|day,5minute,15minute|}', ${2:14})",
          documentation: "Stochastic %K — momentum relative to recent high/low range (0–100). E.g. stoch_k('day', 14) < 20 is oversold." }
      end

      def value(interval, period = 14)
        interval = normalize_interval(interval)
        period   = Integer(period)
        raise ArgumentError, "period must be >= 1" if period < 1

        cache_fetch("stoch_k:#{interval}:#{period}") do
          compute_stoch_k(interval, period)
        end
      end

      private

      def compute_stoch_k(interval, period)
        all_candles = candles(interval)
        raise IndexError, "Insufficient candles for StochK(#{period}): need #{period}, got #{all_candles.size}" if all_candles.size < period

        window       = (0...period).map { |i| all_candles[i] }
        highest_high = window.map { |c| c["high"] }.max
        lowest_low   = window.map { |c| c["low"] }.min
        range        = highest_high - lowest_low
        raise ArgumentError, "high/low range is zero — all candles have the same price" if range == 0

        current_close = window[0]["close"]
        (current_close - lowest_low) / range.to_f * 100
      end
    end
  end
end
