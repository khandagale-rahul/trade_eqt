module TradingEngine
  module Backtesting
    class PositionTracker
      attr_reader :state, :entry_price, :entry_timestamp, :stop_loss_trigger_price

      def initialize(
        position_type:,
        stop_loss_enabled: false,
        stop_loss_percentage: nil,
        trailing_sl_enabled: false,
        trail_percentage: nil,
        trail_step_percentage: nil
      )
        @position_type = position_type.to_sym
        @stop_loss_enabled = stop_loss_enabled
        @stop_loss_percentage = stop_loss_percentage&.to_f
        @trailing_sl_enabled = trailing_sl_enabled
        @trail_percentage = trail_percentage&.to_f
        @trail_step_percentage = trail_step_percentage&.to_f
        @state = :idle
      end

      def idle?
        @state == :idle
      end

      def open?
        @state == :open
      end

      def open_position(price:, timestamp:, quantity: nil)
        raise "Position already open" if open?

        @entry_price = price
        @entry_timestamp = timestamp
        @quantity = quantity
        # @hwm (high-water mark) tracks the most favourable price since entry.
        # Long positions: tracks the highest candle high seen (true HWM).
        # Short positions: tracks the lowest candle low seen (acts as a
        # low-water mark, but stored in @hwm to avoid a separate variable).
        @hwm = price
        @stop_loss_trigger_price = compute_sl_trigger(price)
        @state = :open
      end

      def close_position(price:, timestamp:, reason:)
        raise "No open position" if idle?

        trade = build_trade(price, timestamp, reason)
        @state = :idle
        @entry_price = nil
        @entry_timestamp = nil
        @quantity = nil
        @hwm = nil
        @stop_loss_trigger_price = nil
        trade
      end

      # Updates trailing SL high-water mark from the current candle and tightens
      # the SL trigger if price has moved favorably by at least trail_step_percentage.
      # SL trigger only ever moves in the direction that tightens the stop.
      def update_trailing_sl(candle)
        return unless open? && @trailing_sl_enabled && @trail_percentage && @stop_loss_trigger_price

        if @position_type == :long
          favorable = candle["high"].to_f
          # When trail_step_percentage is nil, update HWM on any strictly higher price.
          # Float::EPSILON ensures `favorable > @hwm` (strict) without a separate branch.
          threshold = @trail_step_percentage ? @hwm * (1 + @trail_step_percentage / 100.0) : @hwm + Float::EPSILON
          if favorable > threshold
            @hwm = favorable
            new_trigger = @hwm * (1 - @trail_percentage / 100.0)
            @stop_loss_trigger_price = new_trigger if new_trigger > @stop_loss_trigger_price
          end
        else
          favorable = candle["low"].to_f
          threshold = @trail_step_percentage ? @hwm * (1 - @trail_step_percentage / 100.0) : @hwm - Float::EPSILON
          if favorable < threshold
            @hwm = favorable
            new_trigger = @hwm * (1 + @trail_percentage / 100.0)
            @stop_loss_trigger_price = new_trigger if new_trigger < @stop_loss_trigger_price
          end
        end
      end

      # Checks if candle's low (long) or high (short) breached the SL trigger.
      # Returns the SL trigger price if triggered, nil otherwise.
      def check_stop_loss(candle)
        return nil unless open? && @stop_loss_enabled && @stop_loss_trigger_price

        if @position_type == :long
          candle["low"].to_f <= @stop_loss_trigger_price ? @stop_loss_trigger_price : nil
        else
          candle["high"].to_f >= @stop_loss_trigger_price ? @stop_loss_trigger_price : nil
        end
      end

      private

      def compute_sl_trigger(price)
        return nil unless @stop_loss_enabled && @stop_loss_percentage

        if @position_type == :long
          price * (1 - @stop_loss_percentage / 100.0)
        else
          price * (1 + @stop_loss_percentage / 100.0)
        end
      end

      def build_trade(exit_price, exit_timestamp, reason)
        pnl = if @position_type == :long
          exit_price - @entry_price
        else
          @entry_price - exit_price
        end

        pnl_pct = (@entry_price.zero? ? 0 : (pnl / @entry_price) * 100)

        {
          entry_price: @entry_price,
          entry_timestamp: @entry_timestamp,
          exit_price: exit_price,
          exit_timestamp: exit_timestamp,
          exit_reason: reason,
          stop_loss_trigger_price: @stop_loss_trigger_price,
          quantity: @quantity,
          pnl: pnl,
          pnl_percentage: pnl_pct
        }
      end
    end
  end
end
