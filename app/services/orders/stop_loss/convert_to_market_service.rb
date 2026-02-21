module Orders
  module StopLoss
    class ConvertToMarketService
      class ConversionError < StandardError; end

      EXCHANGE_STATUSES = %w[placed open trigger_pending].freeze

      def self.call(order:)
        new(order).call
      end

      def initialize(order)
        @order = order
      end

      def call
        if on_exchange?
          result = adapter.modify_order(@order, { order_type: :market, trigger_price: nil })
          raise ConversionError, result[:message] unless result[:success]
        end

        @order.update!(order_type: :market, trigger_price: nil, stop_loss: false)
        @order
      end

      private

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
