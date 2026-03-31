module TradingEngine
  module Backtesting
    class CandleWindow
      # candles_by_interval: { "5minute" => [candles_asc], "day" => [candles_asc] }
      # dependencies: { ["close", "day"] => 2, ["close", "5minute"] => 3 } (max offsets needed)
      def initialize(candles_by_interval:, dependencies:)
        @candles_by_interval = candles_by_interval
        @dependencies = dependencies
        @offsets_needed = compute_offsets_needed
      end

      # Returns data hash in the same format as CandleLoader output:
      # { "5minute" => [candles_desc], "day" => [candles_desc] }
      # where index 0 = current candle (most recent), index 1 = previous, etc.
      def data_at(iteration_interval, step_index)
        current_candle = @candles_by_interval[iteration_interval][step_index]
        current_timestamp = current_candle["timestamp"]

        result = {}
        @candles_by_interval.each do |interval, candles|
          needed = @offsets_needed[interval] || 1
          if interval == iteration_interval
            # Slice from beginning up to and including step_index, then reverse for desc order
            window_start = [ step_index - needed, 0 ].max
            window = candles[window_start..step_index].reverse
            result[interval] = window
          else
            # For other intervals, find candles with timestamp <= current_timestamp
            idx = binary_search_le(candles, current_timestamp)
            next unless idx

            window_start = [ idx - needed, 0 ].max
            window = candles[window_start..idx].reverse

            # When iterating at 5-minute granularity, replace the current day's candle
            # (offset 0) with a synthetic partial-day candle built from 5-minute data
            # seen so far. This prevents look-ahead bias: a stored day candle contains
            # the full session's OHLCV, so indicators like high('day', 0) would return
            # the end-of-day high rather than the running high up to the current step.
            if interval == "day" && iteration_interval == "5minute" && @candles_by_interval.key?("5minute")
              window[0] = partial_day_candle(window[0], step_index)
            end

            result[interval] = window
          end
        end

        result
      end

      def iteration_size(interval)
        @candles_by_interval[interval]&.size || 0
      end

      # Minimum step index at which all intervals have enough history for their required offsets
      def min_start_step(iteration_interval)
        @offsets_needed[iteration_interval] || 0
      end

      def candle_at_step(interval, step_index)
        @candles_by_interval[interval]&.[](step_index)
      end

      private

      def compute_offsets_needed
        offsets = {}
        @dependencies.each do |(_, interval), max_offset|
          offsets[interval] = [ offsets[interval] || 0, max_offset ].max
        end
        offsets
      end

      # Builds a partial day candle from 5-minute data up to fivemin_step_index,
      # replacing the stored complete day candle to eliminate look-ahead bias.
      # open  = first 5-min candle of the session open
      # high  = running max of highs seen so far
      # low   = running min of lows seen so far
      # close = most recent 5-min candle close
      def partial_day_candle(day_candle, fivemin_step_index)
        fivemin = @candles_by_interval["5minute"]
        return day_candle unless fivemin

        current_ts = fivemin[fivemin_step_index]["timestamp"]
        # Midnight IST of the current trading date — the first intraday candle
        # (09:15 IST) is the earliest candle >= this boundary.
        day_start_ist = current_ts.in_time_zone("Asia/Kolkata").beginning_of_day

        first_idx = binary_search_ge(fivemin, day_start_ist)
        return day_candle unless first_idx

        intraday = fivemin[first_idx..fivemin_step_index]
        return day_candle if intraday.empty?

        {
          "timestamp" => day_candle["timestamp"],
          "open"      => intraday.first["open"],
          "high"      => intraday.map { |c| c["high"] }.max,
          "low"       => intraday.map { |c| c["low"] }.min,
          "close"     => intraday.last["close"]
        }
      end

      # Binary search for the first candle with timestamp >= target
      def binary_search_ge(candles, target)
        return nil if candles.empty?

        lo = 0
        hi = candles.size - 1
        result = nil

        while lo <= hi
          mid = (lo + hi) / 2
          mid_ts = candles[mid]["timestamp"]

          if mid_ts >= target
            result = mid
            hi = mid - 1
          else
            lo = mid + 1
          end
        end

        result
      end

      # Binary search for the last candle with timestamp <= target
      def binary_search_le(candles, target)
        return nil if candles.empty?

        lo = 0
        hi = candles.size - 1
        result = nil

        while lo <= hi
          mid = (lo + hi) / 2
          mid_ts = candles[mid]["timestamp"]

          if mid_ts <= target
            result = mid
            lo = mid + 1
          else
            hi = mid - 1
          end
        end

        result
      end
    end
  end
end
