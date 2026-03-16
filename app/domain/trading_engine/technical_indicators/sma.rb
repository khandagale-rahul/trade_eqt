module TradingEngine
  module TechnicalIndicators
    class Sma < Base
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
        { label: "sma", snippet: "sma('${1|day,5minute,15minute|}', ${2:20})",
          documentation: "Simple Moving Average of close prices over the given period (e.g. sma('day', 20))" }
      end

      def value(interval, period)
        interval = normalize_interval(interval)
        period = Integer(period)
        raise ArgumentError, "period must be >= 1" if period < 1

        cache_fetch("sma:#{interval}:#{period}") do
          closes = (0...period).map { |i| candle_at(interval, i)["close"] }
          closes.sum.to_f / period
        end
      end
    end
  end
end
