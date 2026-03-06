module Orders
  module StopLoss
    module PriceCalculator
      HWM_KEY = ->(order_id) { "trailing_sl:hwm:#{order_id}" }
      HWM_TTL = 8.hours.to_i

      # Rounds a raw price to the instrument's tick size, in the direction
      # that keeps the SL conservative (floor for longs, ceil for shorts).
      def round_to_tick(price, tick_size:, long:)
        return price.round(2) unless tick_size&.positive?

        tick_f = tick_size.to_f
        rounded = if long
          (price / tick_f).floor * tick_f
        else
          (price / tick_f).ceil * tick_f
        end

        rounded.round(2)
      end

      # Rounds a trailing trigger price toward the most favorable valid tick.
      # For trailing triggers the direction is opposite to limit price rounding:
      # longs want the highest valid tick (ceil), shorts the lowest (floor).
      def round_trigger_to_tick(price, tick_size:, long:)
        round_to_tick(price, tick_size: tick_size, long: !long)
      end

      # Calculates the limit price for an SL order (0.5% buffer beyond trigger).
      def calculate_sl_limit_price(trigger_price, tick_size:, long:)
        raw = if long
          trigger_price * 0.995  # SELL SL: price below trigger
        else
          trigger_price * 1.005  # BUY SL: price above trigger
        end

        return raw.round(2) unless tick_size&.positive?

        tick_f = tick_size.to_f
        if long
          ((raw / tick_f).floor * tick_f).round(2)
        else
          ((raw / tick_f).ceil * tick_f).round(2)
        end
      end
    end
  end
end
