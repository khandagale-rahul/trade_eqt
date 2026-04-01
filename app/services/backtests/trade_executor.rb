module Backtests
  # Handles all per-instrument trade decisions during a backtest run:
  #   - Entry/exit rule evaluation (delegates to TradingEngine::Rules::Executor)
  #   - Fixed stop-loss checks (intrabar)
  #   - Trailing stop-loss updates and checks
  #   - Entry price (next bar open) and exit price (current bar close) resolution
  #   - Quantity calculation (mirrors Orders::EntryOrderCreator logic)
  class TradeExecutor
    def initialize(backtest:, entry_plan:, exit_plan:, candle_loader:)
      @backtest      = backtest
      @entry_plan    = entry_plan
      @exit_plan     = exit_plan
      @candle_loader = candle_loader
    end

    # Evaluates the entry rule for a set of candidate instruments at bar_timestamp.
    # Returns the subset of instrument_ids where the entry rule is satisfied.
    #
    # @param instrument_ids [Array<Integer>]
    # @param bar_timestamp  [Time]
    # @return [Array<Integer>]
    def entry_signals(instrument_ids:, bar_timestamp:)
      snapshot = @candle_loader.snapshot_for(bar_timestamp: bar_timestamp, instrument_ids: instrument_ids)
      ltp_ctx  = build_ltp_context(snapshot)

      instrument_ids.select do |id|
        data = snapshot[id]
        next false if data.blank?
        TradingEngine::Rules::Executor.call(
          plan:        @entry_plan,
          instrument_id: id,
          data:        data,
          context:     { ltp_override: ltp_ctx }
        )
      rescue
        false
      end
    end

    # Returns true if the exit rule is satisfied for the open position at bar_timestamp.
    #
    # @param open_position [Backtests::OpenPosition]
    # @param bar_timestamp [Time]
    # @return [Boolean]
    def exit_signal?(open_position:, bar_timestamp:)
      return false unless @exit_plan

      id       = open_position.instrument_id
      snapshot = @candle_loader.snapshot_for(bar_timestamp: bar_timestamp, instrument_ids: [ id ])
      data     = snapshot[id]
      return false if data.blank?

      ltp_ctx = build_ltp_context(snapshot)
      TradingEngine::Rules::Executor.call(
        plan:          @exit_plan,
        instrument_id: id,
        data:          data,
        context:       { ltp_override: ltp_ctx }
      )
    rescue
      false
    end

    # Checks if the fixed stop-loss is triggered by the current bar (intrabar check).
    # Long: triggered if bar's low <= sl_trigger
    # Short: triggered if bar's high >= sl_trigger
    #
    # @return [Boolean]
    def stop_loss_triggered?(open_position:, bar_timestamp:)
      return false unless @backtest.stop_loss_enabled?
      return false unless open_position.stop_loss_trigger_price

      bar = @candle_loader.bar_at(instrument_id: open_position.instrument_id, timestamp: bar_timestamp)
      return false unless bar

      if open_position.long?
        bar["low"].to_d <= open_position.stop_loss_trigger_price
      else
        bar["high"].to_d >= open_position.stop_loss_trigger_price
      end
    end

    # Updates the trailing stop-loss high-water-mark for the current bar and checks
    # if the trailing SL is triggered.
    #
    # Long: tracks highest close; trigger = hwm * (1 - trail_pct/100)
    # Short: tracks lowest close; trigger = lwm * (1 + trail_pct/100)
    #
    # Mutates open_position.trailing_sl_hwm and open_position.trailing_sl_trigger.
    #
    # @return [Boolean] true if trailing SL is triggered this bar
    def update_and_check_trailing_sl!(open_position:, bar_timestamp:)
      return false unless @backtest.trailing_sl_enabled?

      bar = @candle_loader.bar_at(instrument_id: open_position.instrument_id, timestamp: bar_timestamp)
      return false unless bar

      current_close = bar["close"].to_d

      if open_position.long?
        if current_close > open_position.trailing_sl_hwm
          new_hwm     = current_close
          new_trigger = (current_close * (1 - @backtest.trail_percentage / 100.0)).round(2)

          if should_update_trigger?(open_position, new_trigger)
            open_position.trailing_sl_hwm     = new_hwm
            open_position.trailing_sl_trigger = new_trigger
          end
        end
        bar["low"].to_d <= open_position.trailing_sl_trigger
      else
        if current_close < open_position.trailing_sl_hwm
          new_hwm     = current_close
          new_trigger = (current_close * (1 + @backtest.trail_percentage / 100.0)).round(2)

          if should_update_trigger?(open_position, new_trigger)
            open_position.trailing_sl_hwm     = new_hwm
            open_position.trailing_sl_trigger = new_trigger
          end
        end
        bar["high"].to_d >= open_position.trailing_sl_trigger
      end
    end

    # Returns the entry price: open of the next 5-minute bar after the signal bar.
    # Returns nil if signal fired on the last available bar (no next bar exists).
    #
    # @return [BigDecimal, nil]
    def entry_price(instrument_id:, signal_timestamp:)
      @candle_loader.next_bar_open(instrument_id: instrument_id, after_timestamp: signal_timestamp)
    end

    # Returns the exit price: close of bar at bar_timestamp.
    #
    # @return [BigDecimal, nil]
    def exit_price(instrument_id:, bar_timestamp:)
      bar = @candle_loader.bar_at(instrument_id: instrument_id, timestamp: bar_timestamp)
      bar ? bar["close"].to_d : nil
    end

    # Calculates the stop-loss trigger price from entry price.
    # Returns nil if stop-loss is not enabled.
    #
    # @return [BigDecimal, nil]
    def stop_loss_price(entry_price)
      return nil unless @backtest.stop_loss_enabled?

      multiplier = if @backtest.long?
        (1 - @backtest.stop_loss_percentage.to_d / 100)
      else
        (1 + @backtest.stop_loss_percentage.to_d / 100)
      end
      (entry_price * multiplier).round(2)
    end

    # Calculates position size. Mirrors Orders::EntryOrderCreator quantity logic.
    #
    # @return [Integer]
    def calculate_quantity(entry_price)
      case @backtest.quantity_mode.to_sym
      when :fixed
        @backtest.quantity.to_i
      when :margin_based
        (@backtest.max_margin_per_order.to_d / entry_price).floor
      when :margin_capped
        [ @backtest.quantity.to_i, (@backtest.max_margin_per_order.to_d / entry_price).floor ].min
      else
        0
      end
    end

    private

    # Builds ltp_override context from the current bar snapshot.
    # The synthetic day[0] close is used as the LTP equivalent.
    def build_ltp_context(snapshot)
      snapshot.each_with_object({}) do |(id, data), ctx|
        day_candles = data["day"]
        ctx[id] = day_candles.first["close"].to_d if day_candles&.first
      end
    end

    # If trail_step_percentage is configured, only update the trigger if the
    # movement exceeds the step threshold.
    def should_update_trigger?(open_position, new_trigger)
      return true unless @backtest.trail_step_percentage.present?
      return true unless open_position.trailing_sl_trigger

      step = @backtest.trail_step_percentage.to_d / 100
      movement = (new_trigger - open_position.trailing_sl_trigger).abs
      threshold = open_position.trailing_sl_trigger * step
      movement >= threshold
    end
  end
end
