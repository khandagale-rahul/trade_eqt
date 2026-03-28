# frozen_string_literal: true

# Orders::OrderLogger
#
# Enqueues a Sidekiq job to append a structured audit event to an OrderLog
# document in MongoDB. The write happens asynchronously so MongoDB latency
# is never on the critical order-processing path.
#
# Usage:
#   Orders::OrderLogger.log(
#     order:      @order,
#     event_type: "order_placed",
#     source:     "Orders::PlaceService",
#     message:    "Order placed at broker",
#     data:       { broker_order_id: "123" }
#   )
#
# No-op for simulation orders. All errors are swallowed so that a Redis/Sidekiq
# failure never interrupts the trading engine.
module Orders
  class OrderLogger
    def self.log(order:, event_type:, source:, message:, data: {}, error: nil)
      new(order, event_type, source, message, data, error).log
    end

    def initialize(order, event_type, source, message, data, error)
      @order      = order
      @event_type = event_type
      @source     = source
      @message    = message
      @data       = data || {}
      @error      = error
    end

    def log
      return unless loggable?

      Orders::WriteLogJob.perform_async(
        @order.id,
        @event_type,
        @source,
        @message,
        @order.status,
        serialize_data,
        error_hash,
        Time.current.iso8601
      )
    rescue => e
      Rails.logger.error("[OrderLogger] Failed to enqueue log for order #{@order.id}: #{e.message}")
    end

    private

    def loggable?
      @order.strategy&.live?
    end

    def serialize_data
      @data.compact.transform_keys(&:to_s)
    end

    def error_hash
      return {} if @error.nil?

      case @error
      when Exception
        { "class" => @error.class.name, "message" => @error.message }
      when Hash
        @error.transform_keys(&:to_s)
      else
        { "message" => @error.to_s }
      end
    end
  end
end
