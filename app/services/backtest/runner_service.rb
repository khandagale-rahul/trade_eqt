class Backtest::RunnerService
  NUMBER_OF_CANDLES = 75 # for 5min interval, can be adjusted based on the rules' dependencies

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

    past_candles = load_candles_before_start_date(merged_deps)
    future_candles = load_candles_from_start_date
    debugger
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
      [ "close", "5minute" ] => no_of_days,
      [ "open", "5minute" ] => no_of_days,
      [ "low", "5minute" ] => no_of_days,
      [ "high", "5minute" ] => no_of_days
    }

    TradingEngine::CandleLoader.call(
      instrument_ids: @backtest.instrument_ids,
      dependencies: dependencies,
      till_day: @backtest.end_date.end_of_day.in_time_zone
    )
  end
end
