module TradingEngine
  module TechnicalIndicators
    class ParseTime
      def initialize(**option)
      end

      def value(hour, minute, second = 0)
        Time.zone.now.change(hour: hour.to_i, minute: minute.to_i, second: second.to_i)
      end
    end
  end
end
