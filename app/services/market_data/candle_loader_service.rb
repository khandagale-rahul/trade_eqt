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
      candles = Instruments::HistoricalCandle
        .where(instrument_id: @instrument_ids, interval: interval)
        .order(timestamp: :desc)
        .group_by(&:instrument_id)

      candles.each do |instrument_id, rows|
        result[instrument_id][interval] = rows.first(max_offset + 1)
      end
    end
  end
end
