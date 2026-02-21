module Orders
  class StopLossOrderCreator
    def self.call(entry_order:)
      new(entry_order).call
    end

    def initialize(entry_order)
      @entry_order = entry_order
      @strategy    = entry_order.strategy
      @execution   = entry_order.strategies_execution
    end

    def call
      trigger_price = calculate_trigger_price

      order_attrs = {
        strategies_execution: @execution,
        instrument:           @entry_order.instrument,
        transaction_type:     @strategy.exit_transaction_type,
        stop_loss:            true
      }

      order = Order.find_or_create_by(order_attrs) do |new_order|
        new_order.user              = @entry_order.user
        new_order.api_configuration = @entry_order.api_configuration
        new_order.strategy          = @strategy
        new_order.order_type        = :sl_m
        new_order.trigger_price     = trigger_price
        new_order.quantity          = @entry_order.filled_quantity
        new_order.exchange          = @entry_order.exchange
        new_order.product_type      = @entry_order.product_type
        new_order.validity          = @entry_order.validity
        new_order.parent_order      = @entry_order
        new_order.tag               = "SL#{@strategy.id}"[0, 20]
      end

      order.previously_new_record? ? order : nil
    rescue ActiveRecord::RecordNotUnique
      nil
    end

    private

    def calculate_trigger_price
      avg_price  = @entry_order.average_price.to_f
      percentage = @strategy.stop_loss_percentage.to_f

      raw = if @strategy.long?
        avg_price * (1 - percentage / 100.0)
      else
        avg_price * (1 + percentage / 100.0)
      end

      round_to_tick(raw)
    end

    def round_to_tick(price)
      tick = instrument_tick_size
      return price.round(2) unless tick&.positive?

      tick_f = tick.to_f
      rounded = if @strategy.long?
        (price / tick_f).floor * tick_f
      else
        (price / tick_f).ceil * tick_f
      end

      rounded.round(2)
    end

    def instrument_tick_size
      instrument = @entry_order.instrument
      exchange_record = instrument.instruments_exchanges.detect(&:nse?) ||
                        instrument.instruments_exchanges.first
      exchange_record&.tick_size
    end
  end
end
