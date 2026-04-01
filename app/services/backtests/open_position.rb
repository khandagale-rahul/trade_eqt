module Backtests
  # Tracks the in-memory state of an open position during a backtest run.
  # Created on entry signal; consumed on exit to produce a Backtests::Trade record.
  class OpenPosition
    attr_reader   :instrument_id, :entry_timestamp, :entry_price, :quantity, :position_type
    attr_accessor :stop_loss_trigger_price, :trailing_sl_trigger, :trailing_sl_hwm

    def initialize(instrument_id:, entry_timestamp:, entry_price:, quantity:, position_type:,
                   stop_loss_trigger_price: nil)
      @instrument_id           = instrument_id
      @entry_timestamp         = entry_timestamp
      @entry_price             = entry_price
      @quantity                = quantity
      @position_type           = position_type.to_sym
      @stop_loss_trigger_price = stop_loss_trigger_price
      @trailing_sl_trigger     = stop_loss_trigger_price
      @trailing_sl_hwm         = entry_price
    end

    def long?  = @position_type == :long
    def short? = @position_type == :short
  end
end
