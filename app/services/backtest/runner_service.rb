class Backtest::RunnerService
  MAX_MINUTES_PER_DAY = 75 * 5 # 75 five-minute candles = 375 minutes (09:10–15:25 IST)
  INTERVAL = 1                 # minutes per step
  FUTURE_CANDLE_TYPE = "minute"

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

    @past_candles   = load_candles_before_start_date(merged_deps)
    @future_candles = load_candles_from_start_date

    run_simulation(entry_plan, exit_plan)

    stats = Backtest::SummaryCalculator.call(backtest: @backtest)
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

  # ---------- candle loading ----------

  def load_candles_before_start_date(dependencies)
    TradingEngine::CandleLoader.call(
      instrument_ids: @backtest.instrument_ids,
      dependencies:   dependencies,
      till_day:       (@backtest.start_date - 1.day).beginning_of_day.in_time_zone
    )
  end

  def load_candles_from_start_date
    no_of_days = (@backtest.end_date - @backtest.start_date + 1).to_i * MAX_MINUTES_PER_DAY
    dependencies = {
      [ "close", FUTURE_CANDLE_TYPE ] => no_of_days,
      [ "open",  FUTURE_CANDLE_TYPE ] => no_of_days,
      [ "low",   FUTURE_CANDLE_TYPE ] => no_of_days,
      [ "high",  FUTURE_CANDLE_TYPE ] => no_of_days
    }

    TradingEngine::CandleLoader.call(
      instrument_ids: @backtest.instrument_ids,
      dependencies:   dependencies,
      till_day:       @backtest.end_date.end_of_day.in_time_zone
    )
  end

  # ---------- simulation loop ----------

  def run_simulation(entry_plan, exit_plan)
    open_positions     = {}          # instrument_id => Backtest::OpenPosition
    trades_buffer      = []
    daily_entry_counts = Hash.new(0) # Date => Integer
    last_timestamp     = nil

    (@backtest.start_date..@backtest.end_date).to_a.each do |date|
      start_time   = date.in_time_zone("Asia/Kolkata").change(hour: 9, min: 10)
      end_time     = date.in_time_zone("Asia/Kolkata").change(hour: 15, min: 25)
      current_time = start_time

      MAX_MINUTES_PER_DAY.times do
        current_time += INTERVAL.minutes
        break if current_time > end_time

        last_timestamp = current_time

        @backtest.instrument_ids.each do |instrument_id|
          # 1. Capture current minute bar before consuming
          current_bar = @future_candles[instrument_id][FUTURE_CANDLE_TYPE][-1]
          if current_bar && current_time == current_bar["timestamp"]
            update_day_candle(instrument_id, current_bar, date)
            @future_candles[instrument_id][FUTURE_CANDLE_TYPE].pop
          end

          context = {
            backtest_time: current_time,
            ltp:           @past_candles[instrument_id]["day"]&.first&.dig("close")
          }

          # 2. Exit pass — check open positions first
          if open_positions.key?(instrument_id)
            position = open_positions[instrument_id]

            unless position.entry_timestamp == current_time # skip the bar we just entered
              close_reason = determine_close_reason(exit_plan, position, instrument_id,
                                                    current_bar, context)
              if close_reason
                ep = resolve_exit_price(position, current_bar, close_reason)
                if ep
                  trades_buffer << build_trade_record(position, current_time, ep, close_reason)
                  open_positions.delete(instrument_id)
                end
              end
            end

            next # no entry while a position is open
          end

          # 3. Entry pass
          max = @backtest.daily_max_entries
          next if max.present? && daily_entry_counts[date] >= max
          next unless is_rule_satisfied?(entry_plan, instrument_id,
                                         @past_candles[instrument_id], context)

          ep = next_bar_open(instrument_id)
          next unless ep # no next bar (signal on last bar of dataset)

          qty = calculate_quantity(ep)
          next if qty <= 0

          open_positions[instrument_id] = Backtest::OpenPosition.new(
            instrument_id:           instrument_id,
            entry_timestamp:         current_time + INTERVAL.minutes,
            entry_price:             ep,
            quantity:                qty,
            position_type:           @backtest.position_type.to_sym,
            stop_loss_trigger_price: stop_loss_price(ep)
          )
          daily_entry_counts[date] += 1
        end
      end
    end

    # Close remaining positions at end_of_backtest
    open_positions.each do |instrument_id, position|
      close_price = @past_candles[instrument_id]["day"][0]["close"].to_d
      trades_buffer << build_trade_record(position, last_timestamp, close_price, :end_of_backtest)
    end

    Backtests::Trade.insert_all(trades_buffer) if trades_buffer.any?
  end

  # ---------- candle helpers ----------

  def update_day_candle(instrument_id, candle, date)
    day = @past_candles[instrument_id]["day"]
    if day[0]["timestamp"] == date.beginning_of_day.in_time_zone
      day[0]["high"]  = [ day[0]["high"],  candle["high"] ].max
      day[0]["low"]   = [ day[0]["low"],   candle["low"]  ].min
      day[0]["close"] = candle["close"]
    else
      day.unshift(candle.merge("timestamp" => date.beginning_of_day.in_time_zone))
    end
  end

  # ---------- exit helpers ----------

  # Priority: trailing SL > fixed SL > exit rule
  def determine_close_reason(exit_plan, position, instrument_id, current_bar, context)
    return nil unless current_bar

    if @backtest.trailing_sl_enabled?
      return :trailing_sl if update_and_check_trailing_sl!(position, current_bar)
    end

    if @backtest.stop_loss_enabled? && position.stop_loss_trigger_price
      triggered = if position.long?
        current_bar["low"].to_d  <= position.stop_loss_trigger_price
      else
        current_bar["high"].to_d >= position.stop_loss_trigger_price
      end
      return :stop_loss if triggered
    end

    if exit_plan
      return :exit_rule if is_rule_satisfied?(exit_plan, instrument_id,
                                              @past_candles[instrument_id], context)
    end

    nil
  end

  def resolve_exit_price(position, current_bar, reason)
    case reason
    when :stop_loss   then position.stop_loss_trigger_price
    when :trailing_sl then position.trailing_sl_trigger
    else current_bar["close"].to_d
    end
  end

  def update_and_check_trailing_sl!(position, bar)
    current_close = bar["close"].to_d
    trail_pct     = @backtest.trail_percentage.to_d

    if position.long?
      if position.trailing_sl_hwm.nil? || current_close > position.trailing_sl_hwm
        new_trigger = (current_close * (1 - trail_pct / 100)).round(2)
        if should_update_trigger?(position, new_trigger)
          position.trailing_sl_hwm     = current_close
          position.trailing_sl_trigger = new_trigger
        end
      end
      position.trailing_sl_trigger && bar["low"].to_d <= position.trailing_sl_trigger
    else
      if position.trailing_sl_hwm.nil? || current_close < position.trailing_sl_hwm
        new_trigger = (current_close * (1 + trail_pct / 100)).round(2)
        if should_update_trigger?(position, new_trigger)
          position.trailing_sl_hwm     = current_close
          position.trailing_sl_trigger = new_trigger
        end
      end
      position.trailing_sl_trigger && bar["high"].to_d >= position.trailing_sl_trigger
    end
  end

  def should_update_trigger?(position, new_trigger)
    return true unless @backtest.trail_step_percentage.present?
    return true unless position.trailing_sl_trigger

    step      = @backtest.trail_step_percentage.to_d / 100
    movement  = (new_trigger - position.trailing_sl_trigger).abs
    threshold = position.trailing_sl_trigger * step
    movement >= threshold
  end

  # ---------- entry helpers ----------

  def next_bar_open(instrument_id)
    @future_candles[instrument_id][FUTURE_CANDLE_TYPE][-1]&.dig("open")&.to_d
  end

  def calculate_quantity(entry_price)
    case @backtest.quantity_mode.to_sym
    when :fixed         then @backtest.quantity.to_i
    when :margin_based  then (@backtest.max_margin_per_order.to_d / entry_price).floor
    when :margin_capped then [ @backtest.quantity.to_i, (@backtest.max_margin_per_order.to_d / entry_price).floor ].min
    else 0
    end
  end

  def stop_loss_price(entry_price)
    return nil unless @backtest.stop_loss_enabled?
    mult = if @backtest.long?
      1 - @backtest.stop_loss_percentage.to_d / 100
    else
      1 + @backtest.stop_loss_percentage.to_d / 100
    end
    (entry_price * mult).round(2)
  end

  # ---------- rule evaluation ----------

  def is_rule_satisfied?(plan, instrument_id, candles, context = {})
    TradingEngine::Rules::Executor.call(
      plan:          plan,
      instrument_id: instrument_id,
      data:          candles,
      context:       context
    )
  rescue StandardError
    false
  end

  # ---------- trade record ----------

  def build_trade_record(position, exit_timestamp, exit_price, exit_reason)
    mult    = position.long? ? 1 : -1
    pnl     = (exit_price - position.entry_price) * position.quantity * mult
    pnl_pct = position.entry_price.nonzero? ? (pnl / (position.entry_price * position.quantity)) * 100 : 0

    {
      backtest_id:             @backtest.id,
      instrument_id:           position.instrument_id,
      position_type:           Backtests::Trade.position_types[@backtest.position_type.to_sym],
      quantity:                position.quantity,
      entry_price:             position.entry_price,
      entry_timestamp:         position.entry_timestamp,
      exit_price:              exit_price,
      exit_timestamp:          exit_timestamp,
      exit_reason:             Backtests::Trade.exit_reasons[exit_reason],
      pnl:                     pnl.round(6),
      pnl_percentage:          pnl_pct.round(4),
      stop_loss_trigger_price: position.stop_loss_trigger_price,
      created_at:              Time.current,
      updated_at:              Time.current
    }
  end
end
