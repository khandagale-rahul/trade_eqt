module TradingEngine
  module Rules
    class Evaluation
      def initialize(instrument_ids:, rules:, context: {}, rule_type: nil)
        @instrument_ids = instrument_ids
        @rules = rules
        @context = context
        @rule_type = rule_type
      end

      def call
        filtered_instrument_ids = []

        ast = parse_rules

        if are_rules_valid?(ast)
          plan = compile_rules(ast)

          @instrument_ids.each_slice(1500) do |batch|
            candle_data = get_candle_data(batch, plan[:dependencies])

            batch.each do |instrument_id|
              next if candle_data[instrument_id].empty?

              begin
                if is_rule_satisfied?(plan, instrument_id, candle_data[instrument_id])
                  filtered_instrument_ids << instrument_id
                end
              rescue => e
                error_details = { instrument_id: instrument_id }
                ExceptionNotifier.notify(e, extra: error_details)
              end
            end
          end
        end

        filtered_instrument_ids
      end

      private

      def parse_rules
        Parser.parse(@rules)
      end

      def are_rules_valid?(ast)
        Validator.call(ast, rule_type: @rule_type)
      end

      def compile_rules(ast)
        Compiler.call(ast)
      end

      def get_candle_data(instrument_ids, dependencies)
        return TradingEngine::CandleLoader.call(
          instrument_ids: instrument_ids,
          dependencies: dependencies
        )

        redis_data = TradingEngine::RedisCandleLoader.call(
          instrument_ids: instrument_ids,
          dependencies: dependencies
        )

        intervals_needed = dependencies.keys.map(&:last).uniq
        missing_ids = instrument_ids.reject do |id|
          redis_data.key?(id) && intervals_needed.all? { |iv| redis_data[id].key?(iv) }
        end

        if missing_ids.any?
          sql_data = TradingEngine::CandleLoader.call(
            instrument_ids: missing_ids,
            dependencies: dependencies
          )
          redis_data.merge!(sql_data)
        end

        redis_data
      end

      def is_rule_satisfied?(plan, instrument_id, candles)
        Executor.call(
          plan: plan,
          instrument_id: instrument_id,
          data: candles,
          context: @context
        )
      end
    end
  end
end
