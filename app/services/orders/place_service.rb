module Orders
  class PlaceService
    class PlacementError < StandardError; end

    def self.call(order:)
      new(order).call
    end

    def initialize(order)
      @order = order
      @api_config = order.api_configuration
    end

    def call
      validate_order!
      validate_api_config!

      adapter = resolve_adapter
      result = adapter.place_order(@order)

      if result[:success]
        update_order_with_response(result)
        dispatch_notification(:placed)
        @order
      else
        handle_failure(result)
      end
    rescue PlacementError
      raise
    rescue => e
      handle_error(e)
    end

    private

    def validate_order!
      raise PlacementError, "Order already placed: #{@order.broker_order_id}" if @order.broker_order_id.present?
      raise PlacementError, "Order is not pending" unless @order.pending?
      raise PlacementError, "Order validation failed: #{@order.errors.full_messages.join(', ')}" unless @order.valid?
    end

    def validate_api_config!
      raise PlacementError, "API configuration not authorized" unless @api_config.oauth_authorized?
      raise PlacementError, "API token expired" if @api_config.token_expired?
    end

    def resolve_adapter
      case @api_config.api_name
      when "zerodha"
        Adapters::ZerodhaAdapter.new(@api_config)
      else
        raise PlacementError, "Unsupported broker: #{@api_config.api_name}"
      end
    end

    def update_order_with_response(result)
      @order.update!(
        broker_order_id: result[:order_id],
        broker_response: result[:raw_response],
        status: "placed",
        status_changed_at: Time.current,
        placed_at: Time.current
      )
    end

    def handle_failure(result)
      @order.update!(
        status: "rejected",
        status_message: result[:message],
        broker_response: result[:raw_response],
        status_changed_at: Time.current
      )
      dispatch_notification(:rejected)
      raise PlacementError, result[:message]
    end

    def handle_error(error)
      Rails.logger.error("[Orders::PlaceService] Error placing order #{@order.id}: #{error.message}")
      Sentry.capture_exception(error) if defined?(Sentry)
      raise
    end

    def dispatch_notification(event)
      return unless @order.strategy&.live?
      return unless @order.user.telegram_notification_enabled?

      message = case event
      when :placed
        "Order placed: #{@order.transaction_type.upcase} #{@order.quantity} #{@order.instrument.symbol} @ #{order_price_text}"
      when :rejected
        "Order rejected: #{@order.transaction_type.upcase} #{@order.quantity} #{@order.instrument.symbol}. Reason: #{@order.status_message}"
      end

      @order.order_notifications.create!(
        recipient: @order.user,
        message: message
      )
    end

    def order_price_text
      case @order.order_type
      when "market" then "MARKET"
      when "limit" then "LIMIT #{@order.price}"
      when "sl" then "SL #{@order.trigger_price}/#{@order.price}"
      when "sl_m" then "SL-M #{@order.trigger_price}"
      end
    end
  end
end
