module Orders
  module StopLoss
    module PriceCalculator
      # Rounds a raw price to the instrument's tick size, in the direction
      # that keeps the SL conservative (floor for longs, ceil for shorts).
      # Uses BigDecimal arithmetic to avoid floating-point precision issues.
      def round_to_tick(price, tick_size:, long:)
        return price.round(2) unless tick_size&.positive?

        tick_d = BigDecimal(tick_size.to_s)
        price_d = BigDecimal(price.to_s)
        ticks = price_d / tick_d
        rounded_ticks = long ? ticks.floor : ticks.ceil
        (rounded_ticks * tick_d).to_f.round(2)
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

        round_to_tick(raw, tick_size: tick_size, long: long)
      end
    end
  end
end
