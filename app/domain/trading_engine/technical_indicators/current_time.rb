module TradingEngine
  module TechnicalIndicators
    class CurrentTime
      def self.compute_dependency(_fn_name, _parameters, dependencies)
        key = [ "close", "day" ]
        dependencies[key] ||= 1
      end

      def self.editor_metadata
        { label: "current_time", snippet: "current_time()", documentation: "Current market time" }
      end

      def initialize(**options)
      end

      def value
        Time.zone.now
      end
    end
  end
end
