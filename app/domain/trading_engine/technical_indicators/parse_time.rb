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

      def initialize(**options)
        @context = options.fetch(:context, {})
      end

      def value(hour, minute, second = 0)
        h, m, s = hour.to_i, minute.to_i, second.to_i
        raise ArgumentError, "hour must be 0-23"   unless h.between?(0, 23)
        raise ArgumentError, "minute must be 0-59" unless m.between?(0, 59)
        raise ArgumentError, "second must be 0-59" unless s.between?(0, 59)
        # In backtest mode use the candle's date so time comparisons are against
        # the historical date, not today's date.
        base = @context[:backtest_time] || Time.zone.now
        base.change(hour: h, min: m, second: s)
      end
    end
  end
end
