module Orders
  class PostbackHandler
    def self.call(api_config:, params:, logger: Rails.logger)
      new(api_config, params, logger).call
    end

    def initialize(api_config, params, logger = Rails.logger)
      @api_config = api_config
      @params = params
      @broker_order_id = params[:order_id]
      @logger = logger
    end

    def call
      order = find_order
      return create_unknown_order_log unless order

      previous_status = order.status
      previous_filled_quantity = order.filled_quantity
      new_status = map_status(@params[:status])

      update_order(order, new_status, previous_status)

      sync_trades_if_filled(order, previous_filled_quantity)
      dispatch_notification(order, previous_status, new_status)
      order
    end

    private

    def find_order
      Order.find_by(
        broker_order_id: @broker_order_id,
        api_configuration: @api_config
      )
    end

    def create_unknown_order_log
      @logger.warn(
        { message: "Unknown order", broker_order_id: @broker_order_id, api_config_id: @api_config.id }
      )
      nil
    end

    def map_status(broker_status)
      StatusMapper.call(broker: @api_config.api_name, status: broker_status)
    end

    def update_order(order, new_status, previous_status)
      attrs = {
        status: new_status,
        status_message: @params[:status_message],
        exchange_order_id: @params[:exchange_order_id],
        filled_quantity: @params[:filled_quantity].to_i,
        pending_quantity: @params[:pending_quantity].to_i,
        cancelled_quantity: @params[:cancelled_quantity].to_i,
        average_price: @params[:average_price],
        exchange_timestamp: parse_timestamp(@params[:exchange_timestamp]),
        last_updated_at: Time.current
      }

      # Only set status_changed_at if status actually changed
      # This triggers the model callback to create status history
      attrs[:status_changed_at] = Time.current if previous_status != new_status

      # Store raw postback in broker_response for audit purposes
      attrs[:broker_response] = order.broker_response.merge(last_postback: @params.to_h)

      order.update!(attrs)

      Orders::OrderLogger.log(
        order:      order,
        event_type: "broker_postback",
        source:     "Orders::PostbackHandler",
        message:    "Broker update: #{previous_status} → #{new_status}",
        data:       {
          from_status:       previous_status,
          to_status:         new_status,
          filled_quantity:   attrs[:filled_quantity],
          pending_quantity:  attrs[:pending_quantity],
          average_price:     attrs[:average_price],
          status_message:    attrs[:status_message],
          exchange_order_id: attrs[:exchange_order_id]
        }
      )
    end

    def sync_trades_if_filled(order, previous_filled_quantity)
      new_filled_quantity = order.filled_quantity
      return if new_filled_quantity <= previous_filled_quantity

      Orders::SyncTradesJob.perform_async(order.id)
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
