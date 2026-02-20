module Orders
  class EntryOrderCreator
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
      orders = []

      @execution.with_lock do
        today_entry_count = @execution.orders.where(transaction_type: @strategy.entry_transaction_type).count
        remaining_slots = @strategy.daily_max_entry - today_entry_count

        return orders if remaining_slots <= 0

        instruments = load_instruments(@instrument_ids.first(remaining_slots))

        instruments.each do |instrument|
          order = create_order(instrument)
          orders << order if order
        end
      end

      orders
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
        transaction_type: @strategy.entry_transaction_type
      }

      order = Order.find_or_create_by(order_attrs) do |new_order|
        new_order.rule_executions_instrument = rule_exec_instrument
        new_order.order_type = @strategy.order_type || :market
        new_order.product_type = @strategy.product_type || :intraday
        new_order.quantity = @strategy.quantity
        new_order.exchange = exchange
        new_order.validity = "day"
        new_order.tag = "ST#{@strategy.id}"[0, 20]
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
