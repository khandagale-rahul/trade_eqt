module Orders
  class StopLossOrderCreator
    include Orders::StopLoss::PriceCalculator

    def self.call(entry_order:)
      new(entry_order).call
    end

    def initialize(entry_order)
      @entry_order = entry_order
      @strategy    = entry_order.strategy
      @execution   = entry_order.strategies_execution
    end

    def call
      order_attrs = {
        strategies_execution: @execution,
        instrument:           @entry_order.instrument,
        transaction_type:     @strategy.exit_transaction_type,
        stop_loss:            true
      }

      order = Order.not_failed.find_or_create_by(order_attrs) do |new_order|
        new_order.user              = @entry_order.user
        new_order.api_configuration = @entry_order.api_configuration
        new_order.strategy          = @strategy
        new_order.order_type        = @strategy.exit_order_type
        new_order.quantity          = @entry_order.filled_quantity
        new_order.exchange          = @entry_order.exchange
        new_order.product_type      = @entry_order.product_type
        new_order.validity          = @entry_order.validity
        new_order.parent_order      = @entry_order
        set_price_fields(new_order)
      end

      order.previously_new_record? ? order : nil
    rescue ActiveRecord::RecordNotUnique
      nil
    end

    private

    def set_price_fields(order)
      tick = instrument_tick_size
      long = @strategy.long?

      case @strategy.exit_order_type&.to_sym
      when :market
        # no trigger or price needed
      when :limit
        order.price = calculate_sl_level(tick: tick, long: long)
      when :sl_m
        order.trigger_price = calculate_sl_level(tick: tick, long: long)
      when :sl
        sl_level = calculate_sl_level(tick: tick, long: long)
        order.trigger_price = sl_level
        order.price = calculate_sl_limit_price(sl_level, tick_size: tick, long: long)
      end
    end

    def calculate_sl_level(tick:, long:)
      avg_price  = @entry_order.average_price.to_f
      percentage = @strategy.stop_loss_percentage.to_f

      raw = if long
        avg_price * (1 - percentage / 100.0)
      else
        avg_price * (1 + percentage / 100.0)
      end

      round_to_tick(raw, tick_size: tick, long: long)
    end

    def instrument_tick_size
      @entry_order.instrument.tick_size
    end
  end
end
