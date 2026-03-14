module TradingEngine
  module TechnicalIndicators
    class Macd < Base
      ARGUMENT_LIST = [
        { name: :interval, type: :string },
        { name: :fast,     type: :integer },
        { name: :slow,     type: :integer }
      ].freeze

      def self.compute_dependency(fn_name, parameters, dependencies)
        interval = parameters[0]
        slow     = (parameters[2] || 26).to_i
        key = [ fn_name, interval ]
        dependencies[key] ||= 0
        dependencies[key] = [ dependencies[key], (slow * 2) - 1 ].max
      end

      def self.editor_metadata
        { label: "macd", snippet: "macd('${1|day,5minute,15minute|}', ${2:12}, ${3:26})",
          documentation: "MACD line (fast EMA − slow EMA). E.g. macd('day', 12, 26) > 0 is bullish momentum." }
      end

      def value(interval, fast = 12, slow = 26)
        interval = normalize_interval(interval)
        fast     = Integer(fast)
        slow     = Integer(slow)
        raise ArgumentError, "fast must be >= 1"   if fast < 1
        raise ArgumentError, "slow must be >= 1"   if slow < 1
        raise ArgumentError, "fast must be < slow" if fast >= slow

        cache_fetch("macd:#{interval}:#{fast}:#{slow}") do
          compute_macd(interval, fast, slow)
        end
      end

      private

      def compute_macd(interval, fast, slow)
        required    = slow * 2
        all_candles = candles(interval)
        raise IndexError, "Insufficient candles for MACD(#{fast},#{slow}): need #{required}, got #{all_candles.size}" if all_candles.size < required

        closes = all_candles.first(required).map { |c| c["close"] }.reverse  # oldest first

        fast_ema = compute_ema(closes, fast)
        slow_ema = compute_ema(closes, slow)
        fast_ema - slow_ema
      end

      def compute_ema(closes_chrono, period)
        k   = 2.0 / (period + 1)
        ema = closes_chrono.first(period).sum.to_f / period
        closes_chrono.drop(period).each { |c| ema = c * k + ema * (1 - k) }
        ema
      end
    end
  end
end
