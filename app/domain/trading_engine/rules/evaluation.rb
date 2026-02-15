module TradingEngine
  module Rules
    class Evaluation
      def initialize(instruments:, rules:)
        @instruments = instruments.distinct
        @rules = rules
      end

      def call
        filtered_instrument_ids = []

        ast = parse_rules

        if are_rules_valid?(ast)
          plan = compile_rules(ast)

          @instruments.find_in_batches(batch_size: 1500).each do |instruments_batch|
            candle_data = get_candle_data(instruments_batch.map(&:id), plan[:dependencies])

            instruments_batch.each do |instrument|
              next if candle_data[instrument.id].empty?

              begin
                if is_rule_satisfied?(plan, instrument, candle_data[instrument.id])
                  filtered_instrument_ids << instrument.id
                end
              rescue => e
                error_details = { method: instrument.id }
                Sentry.capture_exception(e, extra: error_details) if defined?(Sentry)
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
        Validator.call(ast)
      end

      def compile_rules(ast)
        Compiler.call(ast)
      end

      def get_candle_data(instrument_ids, dependencies)
        TradingEngine::CandleLoader.call(
          instrument_ids: instrument_ids,
          dependencies: dependencies
        )
      end

      def is_rule_satisfied?(plan, instrument, candles)
        Executor.call(
          plan: plan,
          instrument_id: instrument.id,
          data: candles
        )
      end
    end
  end
end
