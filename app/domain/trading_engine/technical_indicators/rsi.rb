module TradingEngine
  module TechnicalIndicators
    class Rsi < Base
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
        { label: "rsi", snippet: "rsi('${1|day,5minute,15minute|}', ${2:14})",
          documentation: "Relative Strength Index over the given period (e.g. rsi('day', 14)). Returns 0-100." }
      end

      def value(interval, period)
        interval = normalize_interval(interval)
        period = Integer(period)
        raise ArgumentError, "period must be >= 1" if period < 1

        cache_fetch("rsi:#{interval}:#{period}") do
          compute_rsi(interval, period)
        end
      end

      private

      def compute_rsi(interval, period)
        all_candles = candles(interval)
        required = period * 2
        raise IndexError, "Insufficient candles for RSI(#{period}): need #{required}, got #{all_candles.size}" if all_candles.size < required

        # Candles are DESC (newest first). Take required candles and reverse to chronological.
        closes_chrono = all_candles.first(required).map { |c| c["close"] }.reverse

        # Calculate deltas between consecutive closes
        deltas = closes_chrono.each_cons(2).map { |a, b| b - a }

        # Seed: SMA of gains and losses from the oldest `period` deltas
        seed_deltas = deltas.first(period)
        avg_gain = seed_deltas.sum { |d| d > 0 ? d : 0.0 } / period
        avg_loss = seed_deltas.sum { |d| d < 0 ? d.abs : 0.0 } / period

        # Smooth: Wilder's SMMA over the next `period - 1` deltas
        deltas.last(period - 1).each do |delta|
          gain = delta > 0 ? delta : 0.0
          loss = delta < 0 ? delta.abs : 0.0
          avg_gain = (avg_gain * (period - 1) + gain) / period
          avg_loss = (avg_loss * (period - 1) + loss) / period
        end

        return 50.0 if avg_gain == 0 && avg_loss == 0
        return 100.0 if avg_loss == 0
        return 0.0 if avg_gain == 0

        rs = avg_gain / avg_loss
        100.0 - (100.0 / (1.0 + rs))
      end
    end
  end
end
