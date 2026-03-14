module TradingEngine
  module TechnicalIndicators
    class PivotR1 < Base
      ARGUMENT_LIST = [
        { name: :interval, type: :string }
      ].freeze

      def self.compute_dependency(fn_name, parameters, dependencies)
        return unless parameters[0]

        key = [ fn_name, parameters[0] ]
        dependencies[key] ||= 0
        dependencies[key] = [ dependencies[key], 1 ].max
      end

      def self.editor_metadata
        { label: "pivot_r1", snippet: "pivot_r1('${1|day,5minute,15minute|}')",
          documentation: "Pivot Resistance 1 — 2×Pivot − Low of the previous candle. E.g. ltp() > pivot_r1('day') — breakout above first resistance." }
      end

      def value(interval)
        interval = normalize_interval(interval)

        cache_fetch("pivot_r1:#{interval}") do
          candle = candle_at(interval, 1)
          pivot  = Pivot.new(instrument_id: instrument_id, data: data, context: context).value(interval)
          2 * pivot - candle["low"]
        end
      end
    end
  end
end
