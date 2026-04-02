module TradingEngine
  class CandleLoader
    def self.call(instrument_ids:, dependencies:, till_day: Time.current)
      new(instrument_ids, dependencies, till_day).load
    end

    def initialize(instrument_ids, dependencies, till_day)
      @instrument_ids = instrument_ids
      @dependencies = dependencies
      @till_day = till_day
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
      int_array_type =
        ActiveRecord::ConnectionAdapters::PostgreSQL::OID::Array.new(
          ActiveRecord::Type::Integer.new
        )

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
          WHERE instrument_id = ANY($1)
            AND interval = $2
            AND timestamp >= $3
            AND timestamp <= $4
        ) t
        WHERE rn <= $5
        ORDER BY instrument_id, timestamp DESC
      SQL

      rows = ActiveRecord::Base.connection.exec_query(
        sql,
        "PreloadCandles",
        [
          ActiveRecord::Relation::QueryAttribute.new(
            nil,
            @instrument_ids,
            int_array_type
          ),
          ActiveRecord::Relation::QueryAttribute.new(
            nil,
            Instruments::HistoricalCandle.intervals[interval],
            ActiveRecord::Type::Integer.new
          ),
          ActiveRecord::Relation::QueryAttribute.new(
            nil,
            days_look_back_based_on(interval: interval, max_offset: max_offset),
            ActiveRecord::Type::DateTime.new
          ),
          ActiveRecord::Relation::QueryAttribute.new(
            nil,
            @till_day,
            ActiveRecord::Type::DateTime.new
          ),
          ActiveRecord::Relation::QueryAttribute.new(
            nil,
            max_offset + 1,
            ActiveRecord::Type::Integer.new
          )
        ]
      )

      grouped = Hash.new { |h, k| h[k] = [] }
      rows.each { |r| grouped[r["instrument_id"]] << r }
      grouped.each do |instrument_id, candles|
        next if candles.size < max_offset
        result[instrument_id][interval] = candles
      end
    end

    def days_look_back_based_on(interval:, max_offset:)
      candles_par_day = {
        "minute"  => 75*5,
        "5minute"  => 75,
        "15minute" => 25,
        "day" => 1
      }

      look_back_days = (max_offset + 10.0) / candles_par_day[interval]

      (@till_day - look_back_days.ceil.days).beginning_of_day
    end
  end
end
