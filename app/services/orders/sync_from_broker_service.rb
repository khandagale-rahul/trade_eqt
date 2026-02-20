module Orders
  class SyncFromBrokerService
    def self.call(order:)
      new(order).call
    end

    def initialize(order)
      @order = order
      @api_config = order.api_configuration
    end

    def call
      return { status: "skipped", reason: "no_broker_order_id" } if @order.broker_order_id.blank?

      api_service = resolve_api_service
      api_service.get_order_detail(@order.broker_order_id)
      response = api_service.response

      unless response[:status] == "success"
        return { status: "failed", message: response[:message] || "Failed to fetch order detail" }
      end

      data = (response[:data] || []).last
      return { status: "failed", message: "No order data returned" } if data.nil?

      new_status = map_status(data["status"])
      new_filled_quantity = data["filled_quantity"].to_i

      if @order.status == new_status && @order.filled_quantity == new_filled_quantity
        return { status: "skipped" }
      end

      previous_status = @order.status
      previous_filled_quantity = @order.filled_quantity

      update_order(data, new_status, previous_status)
      sync_trades_if_filled(previous_filled_quantity)
      dispatch_notification(@order, previous_status, new_status)

      { status: "success" }
    rescue => e
      { status: "failed", message: e.message }
    end

    private

    def resolve_api_service
      api_service_class = Brokers::Registry.fetch(@api_config.api_name.to_sym, type: :api_service)
      api_service_class.new(
        api_key: @api_config.api_key,
        access_token: @api_config.access_token,
        user_id: @api_config.user_id,
        api_config_id: @api_config.id
      )
    end

    def map_status(broker_status)
      StatusMapper.call(broker: @api_config.api_name, status: broker_status)
    end

    def update_order(data, new_status, previous_status)
      attrs = {
        status: new_status,
        status_message: data["status_message"],
        exchange_order_id: data["exchange_order_id"],
        filled_quantity: data["filled_quantity"].to_i,
        pending_quantity: data["pending_quantity"].to_i,
        cancelled_quantity: data["cancelled_quantity"].to_i,
        average_price: data["average_price"],
        exchange_timestamp: parse_timestamp(data["exchange_timestamp"]),
        last_updated_at: Time.current
      }

      attrs[:status_changed_at] = Time.current if previous_status != new_status
      attrs[:broker_response] = @order.broker_response.merge(last_sync: data)

      @order.update!(attrs)
    end

    def sync_trades_if_filled(previous_filled_quantity)
      return if @order.filled_quantity <= previous_filled_quantity

      Orders::SyncTradesJob.perform_async(@order.id)
    end

    def dispatch_notification(order, from_status, to_status)
      return if from_status == to_status
      return unless order.strategy&.live?
      return unless order.user.telegram_notification_enabled?

      message = build_notification_message(order, to_status)
      return unless message

      order.order_notifications.create!(
        recipient: order.user,
        message: message
      )
    end

    def build_notification_message(order, status)
      symbol = order.instrument.symbol
      qty = order.quantity
      filled = order.filled_quantity

      case status
      when "completed"
        "Order COMPLETED: #{order.transaction_type.upcase} #{filled}/#{qty} #{symbol} @ avg #{order.average_price}"
      when "rejected"
        "Order REJECTED: #{order.transaction_type.upcase} #{qty} #{symbol}. Reason: #{order.status_message}"
      when "cancelled"
        "Order CANCELLED: #{order.transaction_type.upcase} #{qty} #{symbol}. Filled: #{filled}/#{qty}"
      when "open"
        "Order OPEN: #{order.transaction_type.upcase} #{qty} #{symbol} is now live on exchange"
      else
        nil
      end
    end

    def parse_timestamp(value)
      return nil if value.blank?
      Time.parse(value)
    rescue ArgumentError
      nil
    end
  end
end
