module Orders
  class PlaceService
    include Loggable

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

      @adapter = resolve_adapter
      assign_tag!
      result = @adapter.place_order(@order)

      if result[:success]
        update_order_with_response(result)
        dispatch_notification(:placed)
        @order
      else
        reconcile_or_retry(result)
      end
    rescue PlacementError
      raise
    rescue => e
      ensure_broker_order_id_saved(e)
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

    def assign_tag!
      @order.update_columns(tag: @order.id.to_s)
      @order.tag = @order.id.to_s
    end

    def resolve_adapter
      case @api_config.api_name
      when "zerodha"
        Adapters::ZerodhaAdapter.new(@api_config)
      else
        raise PlacementError, "Unsupported broker: #{@api_config.api_name}"
      end
    end

    def reconcile_or_retry(original_result)
      broker_order = @adapter.find_order_by_tag(@order.tag)

      if broker_order
        log_reconciliation(:reconciled, broker_order_id: broker_order[:order_id])
        update_order_with_response(broker_order)
        dispatch_notification(:reconciled)
        return @order
      end

      log_reconciliation(:retrying)
      retry_result = @adapter.place_order(@order)

      if retry_result[:success]
        log_reconciliation(:retry_succeeded, broker_order_id: retry_result[:order_id])
        update_order_with_response(retry_result)
        dispatch_notification(:placed)
        return @order
      end

      broker_order = @adapter.find_order_by_tag(@order.tag)

      if broker_order
        log_reconciliation(:reconciled, broker_order_id: broker_order[:order_id])
        update_order_with_response(broker_order)
        dispatch_notification(:reconciled)
        return @order
      end

      log_reconciliation(:retry_failed)
      handle_failure(original_result)
    rescue PlacementError
      raise
    rescue => e
      logger.error("[Orders::PlaceService] Reconciliation error for order #{@order.id}: #{e.message}")
      ExceptionNotifier.notify(e)
      handle_failure(original_result)
    end

    def update_order_with_response(result)
      @order.update!(
        broker_order_id: result[:order_id],
        broker_response: result[:raw_response],
        status: "placed",
        status_changed_at: Time.current,
        placed_at: Time.current
      )
      Orders::OrderLogger.log(
        order:      @order,
        event_type: "order_placed",
        source:     "Orders::PlaceService",
        message:    "Order accepted by broker — #{@order.transaction_type.upcase} #{@order.quantity} #{@order.instrument.symbol}",
        data:       { broker_order_id: result[:order_id] }
      )
    end

    def handle_failure(result)
      @order.update!(
        status: "rejected",
        status_message: result[:message],
        broker_response: result[:raw_response],
        status_changed_at: Time.current
      )
      Orders::OrderLogger.log(
        order:      @order,
        event_type: "placement_failed",
        source:     "Orders::PlaceService",
        message:    "Order rejected by broker — #{result[:message]}",
        error:      { message: result[:message] }
      )
      dispatch_notification(:rejected)
      raise PlacementError, result[:message]
    end

    def handle_error(error)
      logger.error("[Orders::PlaceService] Error placing order #{@order.id}: #{error.message}")
      ExceptionNotifier.notify(error)
      raise
    end

    def ensure_broker_order_id_saved(error)
      return unless @order.broker_order_id.present?
      return if @order.broker_order_id == @order.broker_order_id_in_database

      @order.update_columns(broker_order_id: @order.broker_order_id)
      logger.warn("[Orders::PlaceService] Persisted broker_order_id=#{@order.broker_order_id} via update_columns after error: #{error.message}")
    rescue => save_error
      logger.error("[Orders::PlaceService] Failed to persist broker_order_id: #{save_error.message}")
    end

    def log_reconciliation(action, broker_order_id: nil)
      details = "order_id=#{@order.id} tag=#{@order.tag}"
      details += " broker_order_id=#{broker_order_id}" if broker_order_id

      logger.warn("[Orders::PlaceService] Reconciliation #{action} | #{details}")
      ExceptionNotifier.notify_message("Order reconciliation: #{action}", level: :warning, extra: { order_id: @order.id, tag: @order.tag, broker_order_id: broker_order_id })

      Orders::OrderLogger.log(
        order:      @order,
        event_type: "order_reconciled",
        source:     "Orders::PlaceService",
        message:    "Placement reconciliation: #{action}",
        data:       { action: action, broker_order_id: broker_order_id }.compact
      )
    end

    def dispatch_notification(event)
      return unless @order.strategy&.live?
      return unless @order.user.telegram_notification_enabled?

      message = case event
      when :placed
        "Order placed: #{@order.transaction_type.upcase} #{@order.quantity} #{@order.instrument.symbol} @ #{order_price_text}"
      when :rejected
        "Order rejected: #{@order.transaction_type.upcase} #{@order.quantity} #{@order.instrument.symbol}. Reason: #{@order.status_message}"
      when :reconciled
        "Order reconciled: #{@order.transaction_type.upcase} #{@order.quantity} #{@order.instrument.symbol} placed at broker (recovered after placement timeout)"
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
