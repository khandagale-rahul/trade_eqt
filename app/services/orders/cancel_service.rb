module Orders
  class CancelService
    include Loggable

    class CancellationError < StandardError; end

    def self.call(order:)
      new(order).call
    end

    def initialize(order)
      @order = order
      @api_config = order.api_configuration
    end

    def call
      validate_cancellation!

      adapter = resolve_adapter
      result = adapter.cancel_order(@order)

      if result[:success]
        @order.update!(status: "cancelled", status_changed_at: Time.current)
        Orders::OrderLogger.log(
          order:      @order,
          event_type: "order_cancelled",
          source:     "Orders::CancelService",
          message:    "Order cancellation submitted to broker",
          data:       { broker_order_id: @order.broker_order_id }
        )
        dispatch_notification
        @order
      else
        raise CancellationError, result[:message]
      end
    rescue CancellationError
      raise
    rescue => e
      handle_error(e)
    end

    private

    def validate_cancellation!
      raise CancellationError, "Cannot cancel order in #{@order.status} status" unless cancellable_status?
      raise CancellationError, "No broker order ID" unless @order.broker_order_id.present?
      raise CancellationError, "API configuration not authorized" unless @api_config.oauth_authorized?
      raise CancellationError, "API token expired" if @api_config.token_expired?
    end

    def cancellable_status?
      %w[placed open trigger_pending].include?(@order.status)
    end

    def resolve_adapter
      case @api_config.api_name
      when "zerodha"
        Adapters::ZerodhaAdapter.new(@api_config)
      else
        raise CancellationError, "Unsupported broker: #{@api_config.api_name}"
      end
    end

    def dispatch_notification
      return unless @order.strategy&.live?
      return unless @order.user.telegram_notification_enabled?

      @order.order_notifications.create!(
        recipient: @order.user,
        message: "Order cancellation requested: #{@order.transaction_type.upcase} #{@order.quantity} #{@order.instrument.symbol}"
      )
    end

    def handle_error(error)
      logger.error("[Orders::CancelService] Error cancelling order #{@order.id}: #{error.message}")
      ExceptionNotifier.notify(error)
      raise
    end
  end
end
