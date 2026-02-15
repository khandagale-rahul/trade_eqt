module TradingEngine
  module TechnicalIndicators
    class CurrentTime
      def initialize(**option)
      end

      def value
        Time.zone.now
      end
    end
  end
end
