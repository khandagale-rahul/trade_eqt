module TradingEngine
  module TechnicalIndicators
    class Adx < Base
      ARGUMENT_LIST = [
        { name: :interval, type: :string },
        { name: :period,   type: :integer }
      ].freeze

      def self.compute_dependency(fn_name, parameters, dependencies)
        interval, period = parameters[0], parameters[1]
        period = (period || 14).to_i
        key = [ fn_name, interval ]
        dependencies[key] ||= 0
        dependencies[key] = [ dependencies[key], (period * 3) - 1 ].max
      end

      def self.editor_metadata
        { label: "adx", snippet: "adx('${1|day,5minute,15minute|}', ${2:14})",
          documentation: "Average Directional Index — trend strength 0–100 (above 25 = strong trend). E.g. adx('day', 14) > 25" }
      end

      def value(interval, period = 14)
        interval = normalize_interval(interval)
        period   = Integer(period)
        raise ArgumentError, "period must be >= 1" if period < 1

        cache_fetch("adx:#{interval}:#{period}") do
          compute_adx(interval, period)
        end
      end

      private

      def compute_adx(interval, period)
        required    = period * 3
        all_candles = candles(interval)
        raise IndexError, "Insufficient candles for ADX(#{period}): need #{required}, got #{all_candles.size}" if all_candles.size < required

        # Take required candles in DESC order, reverse to chronological (oldest first)
        candles_chrono = all_candles.first(required).reverse

        # Compute TR, +DM, -DM for each consecutive pair
        trs, plus_dms, minus_dms = [], [], []
        candles_chrono.each_cons(2) do |prev, curr|
          tr      = [ curr["high"] - curr["low"],
                      (curr["high"] - prev["close"]).abs,
                      (curr["low"]  - prev["close"]).abs ].max
          up_move = curr["high"] - prev["high"]
          dn_move = prev["low"]  - curr["low"]

          trs       << tr
          plus_dms  << (up_move > dn_move && up_move > 0 ? up_move : 0.0)
          minus_dms << (dn_move > up_move && dn_move > 0 ? dn_move : 0.0)
        end

        # Seed Wilder smoothing: sum of first `period` values
        smoothed_tr    = trs.first(period).sum.to_f
        smoothed_plus  = plus_dms.first(period).sum.to_f
        smoothed_minus = minus_dms.first(period).sum.to_f

        # Apply Wilder smoothing over next `period` values and accumulate DX
        dx_sum = 0.0
        period.times do |i|
          idx = period + i
          smoothed_tr    = smoothed_tr    - smoothed_tr    / period + trs[idx]
          smoothed_plus  = smoothed_plus  - smoothed_plus  / period + plus_dms[idx]
          smoothed_minus = smoothed_minus - smoothed_minus / period + minus_dms[idx]

          dx_sum += compute_dx(smoothed_tr, smoothed_plus, smoothed_minus)
        end

        # Seed ADX = average of accumulated DX values
        adx = dx_sum / period

        # Apply Wilder smoothing over final `period - 1` values
        (period - 1).times do |i|
          idx = (period * 2) + i
          smoothed_tr    = smoothed_tr    - smoothed_tr    / period + trs[idx]
          smoothed_plus  = smoothed_plus  - smoothed_plus  / period + plus_dms[idx]
          smoothed_minus = smoothed_minus - smoothed_minus / period + minus_dms[idx]

          dx  = compute_dx(smoothed_tr, smoothed_plus, smoothed_minus)
          adx = ((period - 1) * adx + dx) / period
        end

        adx
      end

      def compute_dx(smoothed_tr, smoothed_plus, smoothed_minus)
        return 0.0 if smoothed_tr == 0

        plus_di  = 100.0 * smoothed_plus  / smoothed_tr
        minus_di = 100.0 * smoothed_minus / smoothed_tr
        di_sum   = plus_di + minus_di
        return 0.0 if di_sum == 0

        100.0 * (plus_di - minus_di).abs / di_sum
      end
    end
  end
end
