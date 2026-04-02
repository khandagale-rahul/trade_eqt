class Backtest::RunnerService
  NUMBER_OF_CANDLES = 75*5 # for 5min interval, can be adjusted based on the rules' dependencies
  INTERVAL = 1 # for 5min interval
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

    @past_candles = load_candles_before_start_date(merged_deps)
    @future_candles = load_candles_from_start_date
    debugger
    run_simulation(entry_plan, exit_plan)
    @backtest.update!(status: :completed, completed_at: Time.current)
  rescue => e
    @backtest.update!(status: :failed, error_message: e.message)
    raise
  end

  private

  def mark_running!
    @backtest.update!(status: :running, started_at: Time.current, error_message: nil)
  end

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

  def load_candles_before_start_date(dependencies)
    TradingEngine::CandleLoader.call(
      instrument_ids: @backtest.instrument_ids,
      dependencies: dependencies,
      till_day: (@backtest.start_date - 1.day).beginning_of_day.in_time_zone
    )
  end

  def load_candles_from_start_date
    no_of_days = (@backtest.end_date - @backtest.start_date + 1).to_i * NUMBER_OF_CANDLES
    dependencies = {
      [ "close", FUTURE_CANDLE_TYPE ] => no_of_days,
      [ "open", FUTURE_CANDLE_TYPE ] => no_of_days,
      [ "low", FUTURE_CANDLE_TYPE ] => no_of_days,
      [ "high", FUTURE_CANDLE_TYPE ] => no_of_days
    }

    TradingEngine::CandleLoader.call(
      instrument_ids: @backtest.instrument_ids,
      dependencies: dependencies,
      till_day: @backtest.end_date.end_of_day.in_time_zone
    )
  end

  def run_simulation(entry_plan, exit_plan)
    instruments = []
    (@backtest.start_date..@backtest.end_date).to_a.each do |date|
      start_time = date.beginning_of_day.in_time_zone.change(hour: 9, min: 10)
      end_time = date.end_of_day.in_time_zone.change(hour: 15, min: 25)
      current_time = start_time

      NUMBER_OF_CANDLES.times do
        current_time += INTERVAL.minutes
        break if current_time > end_time

        @backtest.instrument_ids.each do |instrument_id|
          first_candle = @future_candles[instrument_id][FUTURE_CANDLE_TYPE][-1]
          if current_time == first_candle["timestamp"]
            if @past_candles[instrument_id]["day"][0]["timestamp"] == date.beginning_of_day.in_time_zone
              @past_candles[instrument_id]["day"][0]["high"] = [ @past_candles[instrument_id]["day"][0]["high"], first_candle["high"] ].max
              @past_candles[instrument_id]["day"][0]["low"] = [ @past_candles[instrument_id]["day"][0]["low"], first_candle["low"] ].min
              @past_candles[instrument_id]["day"][0]["close"] = first_candle["close"]
              @future_candles[instrument_id][FUTURE_CANDLE_TYPE].pop
            else
              @past_candles[instrument_id]["day"].unshift(@future_candles[instrument_id][FUTURE_CANDLE_TYPE].pop)
              @past_candles[instrument_id]["day"][0]["timestamp"] = date.beginning_of_day.in_time_zone
            end
          end

          context = { backtest_time: current_time, ltp: @past_candles[instrument_id]["day"][0]["close"] }
          if is_rule_satisfied?(entry_plan, instrument_id, @past_candles[instrument_id], context)
            instruments << instrument_id
          end
        end
      end
    end
    p "Instruments satisfying entry rule at each step: #{instruments} ??????????????????????????????????????????????????????"
  end

  def is_rule_satisfied?(plan, instrument_id, candles, context = {})
    p "#{instrument_id} ========================================================================================================================"
    TradingEngine::Rules::Executor.call(
      plan: plan,
      instrument_id: instrument_id,
      data: candles,
      context: context
    )
  end
end
