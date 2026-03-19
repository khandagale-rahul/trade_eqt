module TradingEngine
  # Loads candle data from Redis sorted sets for rule evaluation.
  # Provides the same interface and return format as CandleLoader (SQL-based).
  # Called as the first pass in Rules::Evaluation before falling back to SQL.
  class RedisCandleLoader
    MAX_CACHED_CANDLES = 100

    def self.call(instrument_ids:, dependencies:)
      new(instrument_ids, dependencies).load
    end

    def initialize(instrument_ids, dependencies)
      @instrument_ids = instrument_ids
      @dependencies = dependencies
    end

    def load
      grouped = dependencies_by_interval
      result = Hash.new { |h, k| h[k] = {} }

      grouped.each do |interval, max_offset|
        next if (max_offset + 1) > MAX_CACHED_CANDLES

        preload_interval_from_redis(interval, max_offset, result)
      end

      result
    end

    private

    def dependencies_by_interval
      @dependencies.each_with_object({}) do |((_, interval), offset), h|
        h[interval] = [ h[interval] || 0, offset ].max
      end
    end

    def preload_interval_from_redis(interval, max_offset, result)
      return if @instrument_ids.empty?

      count = max_offset + 1

      raw_results = TradeEqt.redis.pipelined do |pipe|
        @instrument_ids.each do |id|
          pipe.zrevrange("candles:#{interval}:#{id}", 0, count - 1, with_scores: true)
        end
      end

      @instrument_ids.each_with_index do |instrument_id, idx|
        entries = raw_results[idx]
        next if entries.nil? || entries.size < count

        candles = entries.map do |member, score|
          data = JSON.parse(member)
          {
            "instrument_id" => instrument_id,
            "timestamp"     => Time.zone.at(score.to_i),
            "open"          => BigDecimal(data["o"].to_s),
            "high"          => BigDecimal(data["h"].to_s),
            "low"           => BigDecimal(data["l"].to_s),
            "close"         => BigDecimal(data["c"].to_s)
          }
        end

        result[instrument_id][interval] = candles
      end
    end
  end
end
