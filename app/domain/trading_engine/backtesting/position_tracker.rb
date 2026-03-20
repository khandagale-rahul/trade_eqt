module TradingEngine
  module Backtesting
    class PositionTracker
      attr_reader :state, :entry_price, :entry_timestamp, :stop_loss_trigger_price

      def initialize(position_type:, stop_loss_enabled: false, stop_loss_percentage: nil)
        @position_type = position_type.to_sym
        @stop_loss_enabled = stop_loss_enabled
        @stop_loss_percentage = stop_loss_percentage&.to_f
        @state = :idle
      end

      def idle?
        @state == :idle
      end

      def open?
        @state == :open
      end

      def open_position(price:, timestamp:)
        raise "Position already open" if open?

        @entry_price = price
        @entry_timestamp = timestamp
        @stop_loss_trigger_price = compute_sl_trigger(price)
        @state = :open
      end

      def close_position(price:, timestamp:, reason:)
        raise "No open position" if idle?

        trade = build_trade(price, timestamp, reason)
        @state = :idle
        @entry_price = nil
        @entry_timestamp = nil
        @stop_loss_trigger_price = nil
        trade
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
          pnl: pnl,
          pnl_percentage: pnl_pct
        }
      end
    end
  end
end
