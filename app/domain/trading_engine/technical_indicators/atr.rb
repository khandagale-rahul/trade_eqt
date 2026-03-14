module TradingEngine
  module TechnicalIndicators
    class Atr < Base
      ARGUMENT_LIST = [
        { name: :interval, type: :string },
        { name: :period, type: :integer }
      ].freeze

      def self.compute_dependency(fn_name, parameters, dependencies)
        interval = parameters[0]
        period   = (parameters[1] || 14).to_i
        key = [ fn_name, interval ]
        dependencies[key] ||= 0
        dependencies[key] = [ dependencies[key], (period * 2) - 1 ].max
      end

      def self.editor_metadata
        { label: "atr", snippet: "atr('${1|day,5minute,15minute|}', ${2:14})",
          documentation: "Average True Range — Wilder-smoothed; loads 2×period candles for warm-up (e.g. atr('day', 14))" }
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
        required    = period * 2
        all_candles = candles(interval)
        raise IndexError, "Insufficient candles for ATR(#{period}): need #{required}, got #{all_candles.size}" if all_candles.size < required

        # Compute TR for each consecutive candle pair (candles are DESC: index 0 = most recent)
        trs = (0...(required - 1)).map do |i|
          high       = all_candles[i]["high"]
          low        = all_candles[i]["low"]
          prev_close = all_candles[i + 1]["close"]
          [ high - low, (high - prev_close).abs, (low - prev_close).abs ].max
        end

        # Seed: SMA of the oldest `period` TRs
        atr = trs.last(period).sum.to_f / period

        # Wilder's SMMA over the remaining period-1 newer TRs (oldest to newest)
        trs.first(period - 1).reverse_each { |tr| atr = (atr * (period - 1) + tr) / period }

        atr
      end
    end
  end
end
