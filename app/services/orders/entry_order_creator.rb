module Orders
  class EntryOrderCreator
    include Loggable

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
        prefetch_ltps(instruments.map(&:id)) unless @strategy.fixed?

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

      order_attrs = {
        user: @strategy.user,
        instrument: instrument,
        api_configuration: @strategy.api_configuration,
        strategy: @strategy,
        strategies_execution: @execution,
        transaction_type: @strategy.entry_transaction_type
      }

      quantity = adjusted_quantity(instrument)
      return nil if quantity.nil?

      order = Order.find_or_create_by(order_attrs) do |new_order|
        new_order.rule_executions_instrument = rule_exec_instrument
        new_order.order_type = @strategy.order_type || :market
        new_order.product_type = @strategy.product_type || :intraday
        new_order.quantity = quantity
        new_order.exchange = instrument.exchange
        new_order.validity = "day"
      end

      order.previously_new_record? ? order : nil
    rescue ActiveRecord::RecordNotUnique
      nil
    rescue => e
      Sentry.capture_exception(e) if defined?(Sentry)
      nil
    end

    def prefetch_ltps(instrument_ids)
      @ltps = {}
      return if instrument_ids.empty?

      values = TradeEqt.redis.mget(*instrument_ids.map { |id| "ltp:#{id}" })
      instrument_ids.each_with_index do |id, i|
        raw = values[i]
        ltp = raw&.to_f
        @ltps[id] = (ltp && ltp > 0) ? ltp : nil
      end
    end

    def adjusted_quantity(instrument)
      if @strategy.fixed?
        @strategy.quantity
      elsif @strategy.margin_based?
        ltp = fetch_ltp(instrument)
        return nil if ltp.nil?

        qty = (@strategy.max_margin_per_order / ltp.to_d).floor
        if qty <= 0
          log_skip(instrument, ltp, @strategy.max_margin_per_order)
          return nil
        end

        qty
      elsif @strategy.margin_capped?
        ltp = fetch_ltp(instrument)
        return nil if ltp.nil?

        max_qty = (@strategy.max_margin_per_order / ltp.to_d).floor
        qty = [ @strategy.quantity, max_qty ].min

        if qty <= 0
          log_skip(instrument, ltp, @strategy.max_margin_per_order)
          return nil
        end

        qty
      else
        raise "Unknown quantity_mode: #{@strategy.quantity_mode}"
      end
    end

    def fetch_ltp(instrument)
      ltp = @ltps[instrument.id]
      if ltp.nil?
        logger.warn(
          "[EntryOrderCreator] Skipping order for instrument #{instrument.id}: LTP is nil"
        )
      end
      ltp
    end

    def log_skip(instrument, ltp, max_margin)
      logger.warn(
        "[EntryOrderCreator] Skipping order for instrument #{instrument.id}: " \
        "LTP #{ltp} exceeds max_margin_per_order #{max_margin}"
      )
    end

    def load_instruments(instrument_ids)
      Instrument.where(id: instrument_ids)
    end
  end
end
