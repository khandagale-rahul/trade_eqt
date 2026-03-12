module TradingEngine
  module TechnicalIndicators
    class ParseTime
      def self.compute_dependency(_fn_name, _parameters, dependencies)
        key = [ "close", "day" ]
        dependencies[key] ||= 1
      end

      def self.editor_metadata
        { label: "parse_time", snippet: "parse_time(${1:9}, ${2:15}, ${3:0})",
          documentation: "Parse a time value (hour, minute, second)" }
      end

      def initialize(**option)
      end

      def value(hour, minute, second = 0)
        Time.zone.now.change(hour: hour.to_i, min: minute.to_i, second: second.to_i)
      end
    end
  end
end
