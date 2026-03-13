module TradingEngine
  module TechnicalIndicators
    class Vwap < Base
      ARGUMENT_LIST = [
        { name: :interval, type: :string }
      ].freeze

      def self.compute_dependency(fn_name, parameters, dependencies)
        interval = parameters[0]
        key = [ fn_name, interval ]
        max_offset = case interval.to_s
        when "5minute"  then 74  # up to 75 candles per intraday session
        when "15minute" then 24  # up to 25 candles per intraday session
        else 1
        end
        dependencies[key] ||= 0
        dependencies[key] = [ dependencies[key], max_offset ].max
      end

      def self.editor_metadata
        { label: "vwap", snippet: "vwap('${1|day,5minute,15minute|}')",
          documentation: "Volume Weighted Average Price — sum(typical_price × volume) / sum(volume) over all session candles. E.g. ltp() > vwap('5minute') is bullish intraday bias." }
      end

      def value(interval)
        interval = normalize_interval(interval)

        cache_fetch("vwap:#{interval}") do
          compute_vwap(interval)
        end
      end

      private

      def compute_vwap(interval)
        all_candles = candles(interval)
        raise IndexError, "No candles loaded for VWAP(#{interval})" if all_candles.empty?

        numerator   = all_candles.sum { |c| ((c["high"] + c["low"] + c["close"]) / 3.0) * c["volume"] }
        denominator = all_candles.sum { |c| c["volume"] }
        raise ArgumentError, "total volume is zero — cannot compute VWAP" if denominator == 0

        numerator / denominator.to_f
      end
    end
  end
end
