module MarketData
  class CandleLoaderService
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
        preload_interval(interval, max_offset, result)
      end

      result
    end

    private

    def dependencies_by_interval
      @dependencies.each_with_object({}) do |((_, interval), offset), h|
        h[interval] = [ h[interval] || 0, offset ].max
      end
    end

    def preload_interval(interval, max_offset, result)
      sql = <<~SQL
        SELECT instrument_id, timestamp, open, high, low, close
        FROM (
          SELECT
            instrument_id,
            timestamp,
            open,
            high,
            low,
            close,
            ROW_NUMBER() OVER (
              PARTITION BY instrument_id
              ORDER BY timestamp DESC
            ) AS rn
          FROM instruments_historical_candles
          WHERE instrument_id in (:instrument_ids)
            AND interval = :interval
            AND timestamp >= :from_time
        ) t
        WHERE rn <= :limit
        ORDER BY instrument_id, timestamp DESC
      SQL

      rows = Instruments::HistoricalCandle
        .find_by_sql([
          sql,
          {
            instrument_ids: @instrument_ids,
            interval: Instruments::HistoricalCandle.intervals[interval],
            from_time: (max_offset + 10).days.ago,
            limit: max_offset + 1
          }
        ])

      rows.group_by(&:instrument_id).each do |instrument_id, candles|
        next if candles.size < (max_offset + 1)
        result[instrument_id][interval] = candles
      end
    end
  end
end
