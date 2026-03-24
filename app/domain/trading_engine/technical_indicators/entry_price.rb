module TradingEngine
  module TechnicalIndicators
    class EntryPrice < Base
      ALLOWED_RULE_TYPES = [ :exit ].freeze

      def self.compute_dependency(_fn_name, _parameters, dependencies)
        key = [ "close", "day" ]
        dependencies[key] ||= 1
      end

      def self.editor_metadata
        { label: "entry_price", snippet: "entry_price()", documentation: "Entry order average price for the current instrument" }
      end

      def value
        entry_prices = context[:entry_prices]
        return nil if entry_prices.nil?

        entry_prices[instrument_id]
      end
    end
  end
end
