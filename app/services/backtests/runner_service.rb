module Backtests
  # Orchestrates a full backtest run.
  #
  # Workflow:
  #   1. Compile entry/exit rules via the existing TradingEngine::Rules pipeline
  #   2. Pre-load all historical candle data in one bulk query
  #   3. Iterate every 5-minute bar in chronological order
  #   4. On each bar: check exits/SL for open positions, then check entry signals
  #   5. Bulk-insert all Backtests::Trade records
  #   6. Compute summary stats
  #
  # Entry price convention: signal fires at bar T → entry at open of bar T+1 (no lookahead).
  # Partial day candle: day[0] is synthesized from 5-minute bars up to bar_timestamp.
  class RunnerService
    def self.call(backtest:)
      new(backtest).run
    end

    def initialize(backtest)
      @backtest = backtest
    end

    def run
      mark_running!

      entry_plan, exit_plan = compile_rules
      merged_deps = merge_dependencies(entry_plan, exit_plan)

      candle_loader = TradingEngine::BacktestCandleLoader.build(
        instrument_ids: @backtest.instrument_ids,
        dependencies:   merged_deps,
        start_date:     @backtest.start_date,
        end_date:       @backtest.end_date
      )

      executor = TradeExecutor.new(
        backtest:      @backtest,
        entry_plan:    entry_plan,
        exit_plan:     exit_plan,
        candle_loader: candle_loader
      )

      run_simulation(candle_loader, executor)

      stats = SummaryCalculator.call(backtest: @backtest)
      @backtest.update!(status: :completed, completed_at: Time.current, summary_stats: stats)
    rescue => e
      @backtest.update!(status: :failed, error_message: e.message)
      raise
    end

    private

    def mark_running!
      @backtest.update!(status: :running, started_at: Time.current, error_message: nil)
    end

    # ---------- rule compilation ----------

    def compile_rules
      entry_plan = compile_rule(@backtest.entry_rule, rule_type: :entry)
      exit_plan  = @backtest.exit_rule.present? ? compile_rule(@backtest.exit_rule, rule_type: :exit) : nil
      [ entry_plan, exit_plan ]
    end

    def compile_rule(raw_rule, rule_type: nil)
      ast = TradingEngine::Rules::Parser.parse(raw_rule)
      TradingEngine::Rules::Validator.call(ast, rule_type: rule_type)
      TradingEngine::Rules::Compiler.call(ast)
    end

    def merge_dependencies(entry_plan, exit_plan)
      deps = entry_plan[:dependencies].dup
      exit_plan&.dig(:dependencies)&.each do |key, offset|
        deps[key] = [ deps[key] || 0, offset ].max
      end
      deps
    end

    # ---------- simulation loop ----------

    def run_simulation(candle_loader, executor)
      bar_timestamps   = candle_loader.bar_timestamps
      instrument_ids   = @backtest.instrument_ids
      open_positions   = {}     # instrument_id => OpenPosition
      trades_buffer    = []
      daily_entry_counts = Hash.new(0)  # date => count

      bar_timestamps.each do |bar_timestamp|
        current_date = bar_timestamp.in_time_zone("Asia/Kolkata").to_date

        # --- Exit pass: check all open positions first ---
        open_positions.keys.each do |instrument_id|
          position = open_positions[instrument_id]
          next if position.entry_timestamp == bar_timestamp  # just entered this bar

          close_reason = determine_close_reason(executor, position, bar_timestamp)
          next unless close_reason

          ep = resolve_exit_price(executor, position, bar_timestamp, close_reason)
          next unless ep

          trades_buffer << build_trade_record(position, bar_timestamp, ep, close_reason)
          open_positions.delete(instrument_id)
        end

        # --- Entry pass: scan available instruments ---
        max_entries = @backtest.daily_max_entries
        next if max_entries.present? && daily_entry_counts[current_date] >= max_entries

        available = instrument_ids - open_positions.keys
        next if available.empty?

        signals = executor.entry_signals(instrument_ids: available, bar_timestamp: bar_timestamp)

        signals.each do |instrument_id|
          break if max_entries.present? && daily_entry_counts[current_date] >= max_entries

          ep = executor.entry_price(instrument_id: instrument_id, signal_timestamp: bar_timestamp)
          next unless ep  # no next bar (signal on last bar of dataset)

          qty = executor.calculate_quantity(ep)
          next if qty <= 0

          sl_price   = executor.stop_loss_price(ep)
          entry_time = find_next_bar_timestamp(bar_timestamps, bar_timestamp) || bar_timestamp

          open_positions[instrument_id] = OpenPosition.new(
            instrument_id:           instrument_id,
            entry_timestamp:         entry_time || bar_timestamp,
            entry_price:             ep,
            quantity:                qty,
            position_type:           @backtest.position_type.to_sym,
            stop_loss_trigger_price: sl_price
          )

          daily_entry_counts[current_date] += 1
        end
      end

      # Close any remaining positions at end of last bar (end_of_backtest)
      last_timestamp = bar_timestamps.last
      open_positions.each do |instrument_id, position|
        ep = executor.exit_price(instrument_id: instrument_id, bar_timestamp: last_timestamp)
        next unless ep
        trades_buffer << build_trade_record(position, last_timestamp, ep, :end_of_backtest)
      end

      Backtests::Trade.insert_all(trades_buffer) if trades_buffer.any?
    end

    # ---------- exit logic ----------

    # Checks exit conditions in priority order: trailing SL > fixed SL > exit rule.
    # Returns the exit reason symbol or nil if no exit should occur.
    def determine_close_reason(executor, position, bar_timestamp)
      if @backtest.trailing_sl_enabled? &&
         executor.update_and_check_trailing_sl!(open_position: position, bar_timestamp: bar_timestamp)
        return :trailing_sl
      end

      if @backtest.stop_loss_enabled? &&
         executor.stop_loss_triggered?(open_position: position, bar_timestamp: bar_timestamp)
        return :stop_loss
      end

      if executor.exit_signal?(open_position: position, bar_timestamp: bar_timestamp)
        return :exit_rule
      end

      nil
    end

    def resolve_exit_price(executor, position, bar_timestamp, reason)
      case reason
      when :stop_loss   then position.stop_loss_trigger_price
      when :trailing_sl then position.trailing_sl_trigger
      else executor.exit_price(instrument_id: position.instrument_id, bar_timestamp: bar_timestamp)
      end
    end

    # ---------- trade record building ----------

    def build_trade_record(position, exit_timestamp, exit_price, exit_reason)
      multiplier = position.long? ? 1 : -1
      pnl        = (exit_price - position.entry_price) * position.quantity * multiplier
      pnl_pct    = position.entry_price.nonzero? ? (pnl / (position.entry_price * position.quantity)) * 100 : 0

      {
        backtest_id:               @backtest.id,
        instrument_id:             position.instrument_id,
        position_type:             Backtests::Trade.position_types[@backtest.position_type.to_sym],
        quantity:                  position.quantity,
        entry_price:               position.entry_price,
        entry_timestamp:           position.entry_timestamp,
        exit_price:                exit_price,
        exit_timestamp:            exit_timestamp,
        exit_reason:               Backtests::Trade.exit_reasons[exit_reason],
        pnl:                       pnl.round(6),
        pnl_percentage:            pnl_pct.round(4),
        stop_loss_trigger_price:   position.stop_loss_trigger_price,
        created_at:                Time.current,
        updated_at:                Time.current
      }
    end

    def find_next_bar_timestamp(bar_timestamps, current_timestamp)
      bar_timestamps.find { |ts| ts > current_timestamp }
    end
  end
end
