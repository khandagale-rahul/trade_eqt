module TradingEngine
  module Backtesting
    INTERVAL_ORDER = { "5minute" => 0, "15minute" => 1, "day" => 2 }.freeze

    class Runner
      def self.call(backtest:)
        new(backtest).run
      end

      def initialize(backtest)
        @backtest = backtest
        @rule_error_count = 0
        @daily_entries = Hash.new(0)
      end

      def run
        @backtest.update!(status: :running, started_at: Time.current)

        entry_plan, exit_plan, merged_deps = compile_rules
        iteration_interval = determine_iteration_interval(merged_deps)

        all_trades = []

        @backtest.instruments.find_each do |instrument|
          trades = process_instrument(
            instrument: instrument,
            entry_plan: entry_plan,
            exit_plan: exit_plan,
            merged_deps: merged_deps,
            iteration_interval: iteration_interval
          )
          all_trades.concat(trades)
        end

        persist_trades(all_trades)

        stats = StatsCalculator.call(all_trades)
        stats[:rule_evaluation_errors] = @rule_error_count if @rule_error_count > 0
        @backtest.update!(
          status: :completed,
          completed_at: Time.current,
          summary_stats: stats
        )
      rescue => e
        @backtest.update!(
          status: :failed,
          completed_at: Time.current,
          error_message: "#{e.class}: #{e.message}"
        )
        raise
      end

      private

      def compile_rules
        entry_ast = TradingEngine::Rules::Parser.parse(@backtest.entry_rule)
        exit_ast = TradingEngine::Rules::Parser.parse(@backtest.exit_rule)

        entry_plan = TradingEngine::Rules::Compiler.call(entry_ast)
        exit_plan = TradingEngine::Rules::Compiler.call(exit_ast)

        entry_deps = entry_plan.delete(:dependencies)
        exit_deps = exit_plan.delete(:dependencies)

        merged_deps = merge_dependencies(entry_deps, exit_deps)

        [ entry_plan, exit_plan, merged_deps ]
      end

      def merge_dependencies(deps_a, deps_b)
        merged = deps_a.dup
        deps_b.each do |key, offset|
          merged[key] = [ merged[key] || 0, offset ].max
        end
        merged
      end

      def determine_iteration_interval(deps)
        intervals = deps.keys.map { |_, interval| interval }.uniq
        if intervals.empty?
          raise ArgumentError, "Rules must reference at least one candle interval (day, 5minute, or 15minute)"
        end
        intervals.min_by { |i| Backtesting::INTERVAL_ORDER.fetch(i, 99) }
      end

      def process_instrument(instrument:, entry_plan:, exit_plan:, merged_deps:, iteration_interval:)
        candles_by_interval = load_candles(instrument.id, merged_deps, iteration_interval)
        return [] if candles_by_interval.empty?

        # If the rule-derived interval is 'day' but 5-minute candles are available,
        # upgrade to 5-minute so the backtest evaluates rules at the same cadence as
        # the live strategy (which runs on every 5-minute candle close).
        effective_interval = if iteration_interval == "day" && candles_by_interval.key?("5minute")
          "5minute"
        else
          iteration_interval
        end

        window = CandleWindow.new(
          candles_by_interval: candles_by_interval,
          dependencies: merged_deps
        )

        tracker = PositionTracker.new(
          position_type: @backtest.position_type,
          stop_loss_enabled: @backtest.stop_loss_enabled?,
          stop_loss_percentage: @backtest.stop_loss_percentage,
          trailing_sl_enabled: @backtest.trailing_sl_enabled?,
          trail_percentage: @backtest.trail_percentage,
          trail_step_percentage: @backtest.trail_step_percentage
        )

        trades = []
        total_steps = window.iteration_size(effective_interval)
        start_step = window.min_start_step(effective_interval)

        (start_step...total_steps).each do |step|
          candle = window.candle_at_step(effective_interval, step)
          next unless candle

          data = window.data_at(effective_interval, step)
          close_price = candle["close"].to_f
          timestamp = candle["timestamp"]

          context = {
            backtest_ltp: close_price,
            backtest_time: timestamp,
            entry_prices: tracker.open? ? { instrument.id => tracker.entry_price } : nil
          }

          if tracker.open?
            tracker.update_trailing_sl(candle)

            # Check SL first
            sl_price = tracker.check_stop_loss(candle)
            if sl_price
              trade = tracker.close_position(price: sl_price, timestamp: timestamp, reason: :stop_loss)
              trades << trade.merge(instrument_id: instrument.id)
              next
            end

            # Check exit rule
            result = evaluate_plan(exit_plan, instrument.id, data, context)
            if result
              trade = tracker.close_position(price: close_price, timestamp: timestamp, reason: :rule)
              trades << trade.merge(instrument_id: instrument.id)
            end
          else
            # Check entry rule
            result = evaluate_plan(entry_plan, instrument.id, data, context)
            if result && daily_entry_allowed?(timestamp)
              quantity = resolve_quantity(close_price)
              tracker.open_position(price: close_price, timestamp: timestamp, quantity: quantity)
              @daily_entries[ist_date(timestamp)] += 1
            end
          end
        end

        # Force-close any open position at end of data.
        # update_trailing_sl is NOT called here — the last candle was already
        # processed in the main loop above, so calling it again would be a
        # redundant double-update.
        if tracker.open?
          last_candle = window.candle_at_step(effective_interval, total_steps - 1)
          if last_candle
            trade = tracker.close_position(
              price: last_candle["close"].to_f,
              timestamp: last_candle["timestamp"],
              reason: :end_of_data
            )
            trades << trade.merge(instrument_id: instrument.id)
          end
        end

        trades
      end

      def daily_entry_allowed?(timestamp)
        return true unless @backtest.daily_max_entries
        @daily_entries[ist_date(timestamp)] < @backtest.daily_max_entries
      end

      def resolve_quantity(entry_price)
        return @backtest.quantity unless @backtest.quantity_mode_margin_based?
        return nil if entry_price <= 0

        (@backtest.max_margin_per_order.to_f / entry_price).floor
      end

      # Candle timestamps are stored as UTC. Convert to IST (UTC+5:30) before
      # extracting the calendar date so daily_entries buckets correctly.
      # Indian market sessions (09:15–15:30 IST) fall fully within the same
      # UTC calendar day, but being explicit prevents surprises if overnight
      # data is ever introduced.
      IST_ZONE = "Asia/Kolkata"

      def ist_date(timestamp)
        timestamp.in_time_zone(IST_ZONE).to_date
      end

      def load_candles(instrument_id, deps, iteration_interval)
        intervals_needed = deps.keys.map { |_, interval| interval }.uniq
        intervals_needed << iteration_interval unless intervals_needed.include?(iteration_interval)
        # Always attempt 5-minute — if data exists, process_instrument upgrades
        # the iteration interval from 'day' to '5minute' for live-strategy parity.
        intervals_needed << "5minute" unless intervals_needed.include?("5minute")

        offsets_per_interval = {}
        deps.each do |(_, interval), max_offset|
          offsets_per_interval[interval] = [ offsets_per_interval[interval] || 0, max_offset ].max
        end

        result = {}
        intervals_needed.each do |interval|
          # Day candles always get extra history before start_date so that offset
          # references like close('day', 1) are satisfied even on the first
          # backtest day when iterating at 5-minute granularity.
          range_start = if interval == "day"
            offset = offsets_per_interval["day"] || 1
            @backtest.start_date.advance(days: -(offset * 2 + 10)).beginning_of_day
          else
            @backtest.start_date.beginning_of_day
          end

          candles = Instruments::HistoricalCandle
            .where(instrument_id: instrument_id)
            .where(interval: interval)
            .where(timestamp: range_start..@backtest.end_date.end_of_day)
            .order(timestamp: :asc)
            .pluck(:timestamp, :open, :high, :low, :close)
            .map do |ts, o, h, l, c|
              {
                "timestamp" => ts,
                "open" => o.to_f,
                "high" => h.to_f,
                "low" => l.to_f,
                "close" => c.to_f
              }
            end

          result[interval] = candles if candles.any?
        end

        result
      end

      def evaluate_plan(plan, instrument_id, data, context)
        TradingEngine::Rules::Executor.call(
          plan: plan,
          instrument_id: instrument_id,
          data: data,
          context: context
        )
      rescue => e
        @rule_error_count += 1
        Sentry.capture_exception(e) if defined?(Sentry) && @rule_error_count <= 10
        false
      end

      def persist_trades(trades)
        return if trades.empty?

        now = Time.current
        rows = trades.map do |t|
          {
            backtest_id: @backtest.id,
            instrument_id: t[:instrument_id],
            position_type: Backtests::Trade.position_types[@backtest.position_type],
            quantity: t[:quantity],
            entry_price: t[:entry_price],
            entry_timestamp: t[:entry_timestamp],
            exit_price: t[:exit_price],
            exit_timestamp: t[:exit_timestamp],
            exit_reason: t[:exit_reason] ? Backtests::Trade.exit_reasons[t[:exit_reason]] : nil,
            stop_loss_trigger_price: t[:stop_loss_trigger_price],
            pnl: t[:pnl],
            pnl_percentage: t[:pnl_percentage],
            created_at: now,
            updated_at: now
          }
        end

        Backtests::Trade.insert_all(rows)
      end
    end
  end
end
