module TradingEngine
  module TechnicalIndicators
    class Ema < Base
      ARGUMENT_LIST = [
        { name: :interval, type: :string },
        { name: :period, type: :integer }
      ].freeze

      def self.compute_dependency(fn_name, parameters, dependencies)
        interval, period = parameters[0], parameters[1]
        key = [ fn_name, interval ]
        dependencies[key] ||= 0
        dependencies[key] = [ dependencies[key], (period * 2) - 1 ].max
      end

      def self.editor_metadata
        { label: "ema", snippet: "ema('${1|day,5minute,15minute|}', ${2:9})",
          documentation: "Exponential Moving Average of close prices over the given period (e.g. ema('day', 9))" }
      end

      def value(interval, period)
        interval = normalize_interval(interval)
        period = Integer(period)
        raise ArgumentError, "period must be >= 1" if period < 1

        cache_fetch("ema:#{interval}:#{period}") do
          compute_ema(interval, period)
        end
      end

      private

      def compute_ema(interval, period)
        all_candles = candles(interval)
        required = period * 2
        raise IndexError, "Insufficient candles for EMA(#{period}): need #{required}, got #{all_candles.size}" if all_candles.size < required

        k = 2.0 / (period + 1)

        # Candles are DESC (newest first). Reverse first `required` to get chronological order.
        closes_chrono = all_candles.first(required).map { |c| c["close"] }.reverse

        # Seed EMA with SMA of the oldest `period` candles
        ema = closes_chrono.first(period).sum.to_f / period

        # Apply EMA forward over the more recent `period` candles
        closes_chrono.last(period).each do |close_price|
          ema = close_price * k + ema * (1 - k)
        end

        ema
      end
    end
  end
end
