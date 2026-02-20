module Orders
  class ExitOrderCreator
    def self.call(execution:, strategy:, rule_execution_id:, instrument_ids:)
      new(execution, strategy, rule_execution_id, instrument_ids).call
    end

    def initialize(execution, strategy, rule_execution_id, instrument_ids)
      @execution = execution
      @strategy = strategy
      @rule_execution_id = rule_execution_id
      @instrument_ids = instrument_ids
    end

    def call
      @execution.with_lock do
        instruments = load_instruments(@instrument_ids)

        instruments.filter_map do |instrument|
          create_order(instrument)
        end
      end
    end

    private

    def create_order(instrument)
      rule_exec_instrument = RuleExecutions::Instrument.find_by(
        rule_execution_id: @rule_execution_id,
        instrument_id: instrument.id
      )

      exchange_record = instrument.instruments_exchanges.detect(&:nse?) || instrument.instruments_exchanges.first
      exchange = exchange_record&.exchange || "nse"

      order_attrs = {
        user: @strategy.user,
        instrument: instrument,
        api_configuration: @strategy.api_configuration,
        strategy: @strategy,
        strategies_execution: @execution,
        transaction_type: @strategy.exit_transaction_type
      }

      order = Order.find_or_create_by(order_attrs) do |new_order|
        new_order.rule_executions_instrument = rule_exec_instrument
        new_order.order_type = @strategy.order_type || :market
        new_order.product_type = @strategy.product_type || :intraday
        new_order.quantity = @strategy.quantity
        new_order.exchange = exchange
        new_order.validity = "day"
        new_order.tag = "ST#{@strategy.id}"[0, 20]

        entry_order = Order.find_by(
          strategies_execution_id: @execution.id,
          instrument_id: instrument.id,
          transaction_type: @strategy.entry_transaction_type
        )
        new_order.parent_order = entry_order
      end

      order.previously_new_record? ? order : nil
    rescue ActiveRecord::RecordNotUnique
      nil
    rescue => e
      Sentry.capture_exception(e) if defined?(Sentry)
      nil
    end

    def load_instruments(instrument_ids)
      Instrument.where(id: instrument_ids).includes(:instruments_exchanges)
    end
  end
end
