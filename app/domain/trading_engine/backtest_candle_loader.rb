module TradingEngine
  # Loads historical candle data for backtesting.
  #
  # Unlike CandleLoader (which anchors to Time.current), this class:
  #   1. Pre-loads all candles for the full date range in one SQL query per interval.
  #   2. Synthesizes a "partial day" candle for day[0] from 5-minute bars accumulated
  #      up to the evaluation timestamp — preventing future data leakage.
  #   3. Provides O(n) in-memory snapshots per bar without additional DB hits.
  #
  # Usage:
  #   loader = TradingEngine::BacktestCandleLoader.build(
  #     instrument_ids: [...],
  #     dependencies:   { ["close", "day"] => 1, ["rsi", "5minute"] => 27 },
  #     start_date:     Date.new(2024, 1, 1),
  #     end_date:       Date.new(2024, 12, 31)
  #   )
  #   loader.snapshot_for(bar_timestamp: time, instrument_ids: [...])
  class BacktestCandleLoader
    IST = "Asia/Kolkata"
    MARKET_OPEN_HOUR   = 9
    MARKET_OPEN_MINUTE = 15

    # Candles per trading day used to calculate pre-load lookback buffer
    CANDLES_PER_DAY = {
      "5minute"  => 75,
      "15minute" => 25,
      "day"      => 1
    }.freeze

    def self.build(instrument_ids:, dependencies:, start_date:, end_date:)
      new(instrument_ids, dependencies, start_date, end_date).tap(&:load!)
    end

    def initialize(instrument_ids, dependencies, start_date, end_date)
      @instrument_ids = instrument_ids
      @dependencies   = dependencies
      @start_date     = start_date
      @end_date       = end_date
      # @store[instrument_id][interval] = [candle_hashes DESC by timestamp]
      @store          = Hash.new { |h, k| h[k] = {} }
    end

    # Returns a candle data snapshot for all instruments at a given bar timestamp.
    # The returned hash is in the exact format expected by TradingEngine::Rules::Executor.
    #
    # For the "day" interval, day[0] is a synthetic partial-day candle built from
    # 5-minute bars from market open up to bar_timestamp. day[1+] are actual EOD candles.
    #
    # @param bar_timestamp  [Time]           evaluation timestamp (the 5-minute bar's start time)
    # @param instrument_ids [Array<Integer>] subset to build snapshot for
    # @return [Hash] { instrument_id => { "interval" => [candles DESC] } }
    def snapshot_for(bar_timestamp:, instrument_ids:)
      instrument_ids.each_with_object({}) do |id, result|
        data = build_instrument_snapshot(id, bar_timestamp)
        result[id] = data if data.present?
      end
    end

    # Returns the open price of the first 5-minute bar after `after_timestamp` for the instrument.
    # Used to compute the entry price (signal fires at bar T → entry at open of bar T+1).
    #
    # @return [BigDecimal, nil] nil if no subsequent bar exists (signal on last bar)
    def next_bar_open(instrument_id:, after_timestamp:)
      bars = @store[instrument_id]["5minute"]
      return nil unless bars

      # @store is DESC; find the first bar with timestamp > after_timestamp by searching from end
      next_bar = bars.reverse.find { |c| cast_timestamp(c["timestamp"]) > after_timestamp }
      next_bar ? cast_decimal(next_bar["open"]) : nil
    end

    # Returns the raw 5-minute bar hash for a given instrument and timestamp.
    # Used for intrabar SL/TSL checks.
    #
    # @return [Hash, nil]  { "open" =>..., "high" =>..., "low" =>..., "close" =>... }
    def bar_at(instrument_id:, timestamp:)
      bars = @store[instrument_id]["5minute"]
      return nil unless bars

      bars.find { |c| cast_timestamp(c["timestamp"]) == timestamp }
    end

    # All unique 5-minute bar timestamps that fall within [start_date, end_date],
    # sorted ascending. Derived from actual stored data — reflects real trading days.
    #
    # @return [Array<Time>]
    def bar_timestamps
      @bar_timestamps ||= begin
        start_ts = @start_date.in_time_zone(IST).beginning_of_day
        end_ts   = @end_date.in_time_zone(IST).end_of_day

        timestamps = Set.new
        @store.each_value do |intervals|
          (intervals["5minute"] || []).each do |c|
            ts = cast_timestamp(c["timestamp"])
            timestamps << ts if ts >= start_ts && ts <= end_ts
          end
        end
        timestamps.sort
      end
    end

    # Performs the one-time bulk SQL load for all instruments and intervals.
    def load!
      load_5minute_candles
      load_day_candles     if references_day_interval?
      load_15minute_candles if references_interval?("15minute")
    end

    private

    # ---------- snapshot building ----------

    def build_instrument_snapshot(instrument_id, bar_timestamp)
      data = {}

      if references_day_interval?
        partial = synthesize_partial_day_candle(instrument_id, bar_timestamp)
        return nil unless partial  # no intraday data yet (e.g., before market open)

        max_day_offset = max_offset_for("day")
        bar_date       = bar_timestamp.in_time_zone(IST).to_date
        prev_days      = (@store[instrument_id]["day"] || []).select do |c|
          cast_timestamp(c["timestamp"]).in_time_zone(IST).to_date < bar_date
        end

        data["day"] = [ partial ] + prev_days.first(max_day_offset)
      end

      if references_interval?("5minute")
        max_5m = max_offset_for("5minute")
        eligible = (@store[instrument_id]["5minute"] || []).select do |c|
          cast_timestamp(c["timestamp"]) <= bar_timestamp
        end
        data["5minute"] = eligible.first(max_5m + 1)
      end

      if references_interval?("15minute")
        max_15m = max_offset_for("15minute")
        eligible = (@store[instrument_id]["15minute"] || []).select do |c|
          cast_timestamp(c["timestamp"]) <= bar_timestamp
        end
        data["15minute"] = eligible.first(max_15m + 1)
      end

      data
    end

    # Builds a synthetic "current day so far" candle from 5-minute bars
    # from market open up to and including bar_timestamp.
    #
    # This replaces the EOD day candle at offset=0, which would contain
    # future price data not available at bar_timestamp.
    def synthesize_partial_day_candle(instrument_id, bar_timestamp)
      bar_date   = bar_timestamp.in_time_zone(IST).to_date
      day_start  = bar_date.in_time_zone(IST) + MARKET_OPEN_HOUR.hours + MARKET_OPEN_MINUTE.minutes

      intraday_bars = (@store[instrument_id]["5minute"] || []).select do |c|
        ts = cast_timestamp(c["timestamp"])
        ts >= day_start && ts <= bar_timestamp
      end
      return nil if intraday_bars.empty?

      # intraday_bars is DESC: first = most recent (bar_timestamp), last = 9:15 bar
      {
        "instrument_id" => instrument_id,
        "timestamp"     => bar_timestamp,
        "open"          => cast_decimal(intraday_bars.last["open"]),
        "high"          => intraday_bars.map { |c| cast_decimal(c["high"]) }.max,
        "low"           => intraday_bars.map { |c| cast_decimal(c["low"]) }.min,
        "close"         => cast_decimal(intraday_bars.first["close"])
      }
    end

    # ---------- SQL loading ----------

    # Loads ALL 5-minute candles from preload_start to end_date.
    # Includes a lookback buffer before start_date for indicator warm-up.
    def load_5minute_candles
      max_day_offset = references_day_interval? ? max_offset_for("day") : 0
      # Buffer: each trading day ~= 1.5 calendar days (accounts for weekends/holidays)
      preload_from = @start_date - ([ max_day_offset, 5 ].max * 2).days

      fetch_candles_into_store(
        interval:      "5minute",
        from:          preload_from.beginning_of_day,
        to:            @end_date.in_time_zone(IST).end_of_day,
        limit_per_row: nil  # load all — slicing happens in snapshot_for
      )
    end

    # Loads EOD day candles BEFORE start_date (used for day[1], day[2], ...).
    # day[0] is always synthesized from 5-minute data; never load current-day EOD.
    def load_day_candles
      max_day_offset = max_offset_for("day")
      return if max_day_offset < 1  # only day[0] is needed; all synthesized

      # Need max_day_offset previous-day candles before start_date
      # Multiply by 2 as calendar-day buffer for weekends/holidays
      preload_from = @start_date - (max_day_offset * 2 + 10).days

      fetch_candles_into_store(
        interval: "day",
        from:     preload_from.beginning_of_day,
        to:       (@start_date - 1.day).in_time_zone(IST).end_of_day,
        limit_per_row: nil
      )
    end

    def load_15minute_candles
      max_15m = max_offset_for("15minute")
      preload_from = @start_date - ((max_15m + 10.0) / CANDLES_PER_DAY["15minute"]).ceil.days

      fetch_candles_into_store(
        interval:      "15minute",
        from:          preload_from.beginning_of_day,
        to:            @end_date.in_time_zone(IST).end_of_day,
        limit_per_row: nil
      )
    end

    def fetch_candles_into_store(interval:, from:, to:, limit_per_row:)
      int_array_type = ActiveRecord::ConnectionAdapters::PostgreSQL::OID::Array.new(
        ActiveRecord::Type::Integer.new
      )

      sql = <<~SQL
        SELECT instrument_id, timestamp, open, high, low, close
        FROM instruments_historical_candles
        WHERE instrument_id = ANY($1)
          AND interval = $2
          AND timestamp >= $3
          AND timestamp <= $4
        ORDER BY instrument_id, timestamp DESC
      SQL

      rows = ActiveRecord::Base.connection.exec_query(
        sql,
        "BacktestPreloadCandles[#{interval}]",
        [
          ActiveRecord::Relation::QueryAttribute.new(nil, @instrument_ids, int_array_type),
          ActiveRecord::Relation::QueryAttribute.new(nil, Instruments::HistoricalCandle.intervals[interval], ActiveRecord::Type::Integer.new),
          ActiveRecord::Relation::QueryAttribute.new(nil, from, ActiveRecord::Type::DateTime.new),
          ActiveRecord::Relation::QueryAttribute.new(nil, to,   ActiveRecord::Type::DateTime.new)
        ]
      )

      rows.each do |row|
        id = row["instrument_id"]
        @store[id][interval] ||= []
        @store[id][interval] << row
      end
      # Each instrument's candles are already DESC (ordered by the SQL query)
    end

    # ---------- dependency helpers ----------

    def references_day_interval?
      references_interval?("day")
    end

    def references_interval?(interval)
      @dependencies.keys.any? { |k| k[1] == interval }
    end

    def max_offset_for(interval)
      @dependencies
        .select { |k, _| k[1] == interval }
        .values
        .max || 0
    end

    # ---------- type coercion ----------

    def cast_timestamp(value)
      return value if value.is_a?(Time) || value.is_a?(ActiveSupport::TimeWithZone)
      Time.parse(value.to_s).in_time_zone(IST)
    end

    def cast_decimal(value)
      return value if value.is_a?(BigDecimal)
      BigDecimal(value.to_s)
    end
  end
end
