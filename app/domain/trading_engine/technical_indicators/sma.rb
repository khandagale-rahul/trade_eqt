module TradingEngine
  module TechnicalIndicators
    class Sma < Base
      ARGUMENT_LIST = [
        { name: :interval, type: :string },
        { name: :period, type: :integer }
      ].freeze

      def value(interval, period)
        interval = normalize_interval(interval)
        period = Integer(period)
        raise ArgumentError, "period must be >= 1" if period < 1

        cache_fetch("sma:#{interval}:#{period}") do
          closes = (0...period).map { |i| candle_at(interval, i)["close"] }
          closes.sum / period
        end
      end
    end
  end
end
