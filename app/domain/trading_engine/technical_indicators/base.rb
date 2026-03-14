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

      # Computes candle dependency for this indicator and merges into the dependencies hash.
      # Default: OHLC-style — track [fn_name, interval] => max(offset, 1).
      # Subclasses with different candle requirements (e.g. SMA, EMA) override this.
      # No-parameter indicators (e.g. ltp) must override this — they do not inherit Base.
      def self.compute_dependency(fn_name, parameters, dependencies)
        return unless parameters[0]

        key = [ fn_name, parameters[0] ]
        dependencies[key] ||= 0
        dependencies[key] = [ dependencies[key], parameters[1] || 0, 1 ].max
      end

      # Monaco editor autocomplete metadata. Subclasses override to opt in.
      def self.editor_metadata
        nil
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
        cache.key?(key) ? cache[key] : cache[key] = yield
      end
    end
  end
end
