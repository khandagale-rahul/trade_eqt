module Orders
  module StopLoss
    class ConvertToMarketService
      class ConversionError < StandardError; end

      EXCHANGE_STATUSES = %w[placed open trigger_pending].freeze

      def self.call(order:, quantity: nil)
        new(order, quantity).call
      end

      def initialize(order, quantity = nil)
        @order = order
        @quantity = quantity
      end

      def call
        if on_exchange?
          params = { order_type: :market, trigger_price: 0 }
          params[:quantity] = @quantity if quantity_adjustment?
          result = adapter.modify_order(@order, params)
          raise ConversionError, result[:message] unless result[:success]
        end

        update_attrs = { order_type: :market, trigger_price: nil }
        update_attrs[:quantity] = @quantity if quantity_adjustment?
        @order.update!(update_attrs)
        @order.increment!(:modify_count) if on_exchange?

        Orders::OrderLogger.log(
          order:      @order,
          event_type: "sl_converted_to_market",
          source:     "Orders::StopLoss::ConvertToMarketService",
          message:    "SL order converted to MARKET (exit rule matched)",
          data:       { quantity: @order.quantity }
        )

        @order
      end

      private

      def quantity_adjustment?
        !@quantity.nil? && @quantity != @order.quantity
      end

      def on_exchange?
        EXCHANGE_STATUSES.include?(@order.status)
      end

      def adapter
        api_config = @order.api_configuration
        case api_config.api_name
        when "zerodha"
          Orders::Adapters::ZerodhaAdapter.new(api_config)
        else
          raise ConversionError, "Unsupported broker: #{api_config.api_name}"
        end
      end
    end
  end
end
