module TradingEngine
  module TechnicalIndicators
    class Base
      attr_reader :instrument_id, :data, :context

      def initialize(instrument_id:, data:, context: {})
        @instrument_id = instrument_id
        @data       = data
        @context    = context
      end

      def value(*args)
        raise NotImplementedError, "#{self.class.name} must implement #value"
      end

      protected

      def normalize_interval(interval)
        interval.to_s
      end

      def normalize_offset(offset)
        Integer(offset || 0)
      end

      def candles(interval)
        data.fetch(interval) do
          raise KeyError, "No candle data loaded for interval=#{interval}"
        end
      end

      def candle_at(interval, offset)
        candles(interval)[offset] or
          raise IndexError, "No candle at offset=#{offset} for interval=#{interval}"
      end

      def cache
        context[:indicator_cache] ||= {}
      end

      def cache_fetch(key)
        key = "#{instrument_id}:#{key}"
        cache[key] ||= yield
      end
    end
  end
end
