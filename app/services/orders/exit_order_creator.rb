module Orders
  class ExitOrderCreator
    include Loggable
    include Orders::StopLoss::PriceCalculator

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
        entry_orders = preload_entry_orders

        prefetch_ltps(instruments.map(&:id)) if needs_ltp?

        instruments.filter_map do |instrument|
          create_order(instrument, entry_orders[instrument.id])
        end
      end
    end

    private

    def needs_ltp?
      @strategy.exit_order_type_limit? ||
      @strategy.exit_order_type_sl?    ||
      @strategy.exit_order_type_sl_m?
    end

    def create_order(instrument, entry_order)
      active_sl_order = @execution.exit_orders
        .where(instrument_id: instrument.id)
        .where(status: %w[pending placed open trigger_pending])
        .first

      if active_sl_order
        convert_sl_to_market(active_sl_order, entry_order)
        return nil
      end

      rule_exec_instrument = RuleExecutions::Instrument.find_by(
        rule_execution_id: @rule_execution_id,
        instrument_id: instrument.id
      )

      order_attrs = {
        user: entry_order.user,
        instrument: instrument,
        api_configuration: entry_order.api_configuration,
        strategy: @strategy,
        strategies_execution: @execution,
        transaction_type: entry_order.transaction_type_buy? ? "sell" : "buy"
      }

      ltp = nil
      if needs_ltp?
        ltp = fetch_ltp(instrument.id)
        return nil if ltp.nil?
      end

      order = Order.not_failed.find_or_create_by(order_attrs) do |new_order|
        new_order.rule_executions_instrument = rule_exec_instrument
        new_order.order_type = @strategy.exit_order_type
        new_order.product_type = entry_order.product_type
        new_order.quantity = entry_order.filled_quantity
        new_order.exchange = instrument.exchange
        new_order.validity = "day"
        new_order.parent_order = entry_order
        new_order.price = calculate_exit_limit_price(ltp, instrument, entry_order) if @strategy.exit_order_type_limit?
        if @strategy.exit_order_type_sl? || @strategy.exit_order_type_sl_m?
          trigger = calculate_exit_trigger_price(ltp, instrument, entry_order)
          new_order.trigger_price = trigger
          new_order.price = calculate_exit_sl_price(trigger, instrument, entry_order) if @strategy.exit_order_type_sl?
        end
      end

      if order.previously_new_record?
        Orders::OrderLogger.log(
          order:      order,
          event_type: "order_created",
          source:     "Orders::ExitOrderCreator",
          message:    "Exit order created — #{order.transaction_type.upcase} #{order.quantity} #{instrument.symbol}",
          data:       {
            order_type:    order.order_type,
            quantity:      order.quantity,
            price:         order.price,
            trigger_price: order.trigger_price,
            ltp:           ltp
          }
        )
        order
      end
    rescue ActiveRecord::RecordNotUnique
      nil
    rescue => e
      ExceptionNotifier.notify(e)
      nil
    end

    # Called when the exit rule fires while an active SL order is open.
    # Live: cancels any still-active entry leg, then asks the broker to convert the
    #       SL to a market order (ConvertToMarketService handles the API call).
    # Simulation: fills the SL locally at current LTP (falls back to entry avg_price
    #             if LTP is unavailable). No broker calls are made.
    def convert_sl_to_market(sl_order, entry_order)
      if @strategy.simulation?
        # Read LTP directly from Redis — not from @ltps, which is only prefetched
        # when the new exit order itself requires a price (market-type exits don't).
        # Entry cancellation is skipped: simulation entry orders are fully filled
        # before the exit rule can fire, so there is never an active entry to cancel.
        raw_ltp = TradeEqt.redis.get("ltp:#{entry_order.instrument_id}")&.to_f
        ltp = (raw_ltp && raw_ltp > 0) ? raw_ltp : entry_order.average_price.to_f
        sl_order.update!(
          status: "completed",
          order_type: :market,
          trigger_price: nil,
          quantity: entry_order.filled_quantity,
          average_price: ltp,
          filled_quantity: entry_order.filled_quantity,
          status_changed_at: Time.current
        )
      else
        cancel_entry_order_if_active(entry_order)
        entry_order.reload
        Orders::StopLoss::ConvertToMarketService.call(order: sl_order, quantity: entry_order.filled_quantity)
      end
    rescue => e
      ExceptionNotifier.notify(e)
      logger.error("[ExitOrderCreator] SL conversion failed for order #{sl_order.id}: #{e.message}")
      notify_sl_conversion_failure(sl_order, e)
    end

    def notify_sl_conversion_failure(sl_order, error)
      return unless sl_order.strategy&.active_mode?
      return unless sl_order.user.telegram_notification_enabled?

      symbol = sl_order.instrument.symbol
      sl_order.order_notifications.create!(
        recipient: sl_order.user,
        message: "Exit rule matched for #{symbol}, but SL conversion failed (#{error.message}). The SL order may have already triggered. Please verify your position."
      )
    rescue => e
      logger.error("[ExitOrderCreator] Failed to create conversion failure notification: #{e.message}")
    end

    def cancel_entry_order_if_active(entry_order)
      return unless entry_order.status.in?(%w[placed open trigger_pending])

      Orders::CancelService.call(order: entry_order)
    rescue Orders::CancelService::CancellationError => e
      logger.error("[ExitOrderCreator] Failed to cancel entry order #{entry_order.id}: #{e.message}")
      ExceptionNotifier.notify(e)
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

    def fetch_ltp(instrument_id)
      @ltps&.fetch(instrument_id, nil)
    end

    def calculate_exit_limit_price(ltp, instrument, entry_order)
      long = entry_order.transaction_type_buy?
      raw = long ? ltp * 0.999 : ltp * 1.001
      round_to_tick(raw, tick_size: instrument.tick_size, long: long)
    end

    def calculate_exit_trigger_price(ltp, instrument, entry_order)
      long = entry_order.transaction_type_buy?
      raw = long ? ltp * 0.999 : ltp * 1.001
      # Exit triggers sit below LTP (long) or above LTP (short), so the conservative
      # direction matches the SL limit price direction — floor for long, ceil for short.
      # This is the opposite of entry triggers, which use round_trigger_to_tick.
      round_to_tick(raw, tick_size: instrument.tick_size, long: long)
    end

    def calculate_exit_sl_price(trigger, instrument, entry_order)
      long = entry_order.transaction_type_buy?
      calculate_sl_limit_price(trigger, tick_size: instrument.tick_size, long: long)
    end

    def load_instruments(instrument_ids)
      Instrument.where(id: instrument_ids)
    end

    def preload_entry_orders
      Order.where(
        strategies_execution_id: @execution.id,
        instrument_id: @instrument_ids,
        transaction_type: @strategy.entry_transaction_type
      ).index_by(&:instrument_id)
    end
  end
end
