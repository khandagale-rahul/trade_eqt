module Orders
  class ModifyService
    include Loggable

    class ModificationError < StandardError; end

    def self.call(order:, params:)
      new(order, params).call
    end

    def initialize(order, params)
      @order = order
      @params = params
      @api_config = order.api_configuration
    end

    def call
      validate_modification!

      adapter = resolve_adapter
      result = adapter.modify_order(@order, @params)

      if result[:success]
        update_order_with_modification
        @order
      else
        raise ModificationError, result[:message]
      end
    rescue ModificationError
      raise
    rescue => e
      handle_error(e)
    end

    private

    def validate_modification!
      raise ModificationError, "Cannot modify order in #{@order.status} status" unless modifiable_status?
      raise ModificationError, "No broker order ID" unless @order.broker_order_id.present?
      raise ModificationError, "API configuration not authorized" unless @api_config.oauth_authorized?
      raise ModificationError, "API token expired" if @api_config.token_expired?
    end

    def modifiable_status?
      @order.open? || @order.trigger_pending?
    end

    def resolve_adapter
      case @api_config.api_name
      when "zerodha"
        Adapters::ZerodhaAdapter.new(@api_config)
      else
        raise ModificationError, "Unsupported broker: #{@api_config.api_name}"
      end
    end

    def update_order_with_modification
      updates = @params.slice(:quantity, :price, :trigger_price, :order_type, :validity, :disclosed_quantity)
      updates[:last_updated_at] = Time.current
      @order.update!(updates.compact)
      @order.increment!(:modify_count)
      Orders::OrderLogger.log(
        order:      @order,
        event_type: "order_modified",
        source:     "Orders::ModifyService",
        message:    "Order modified at broker",
        data:       updates.except(:last_updated_at).compact
      )
    end

    def handle_error(error)
      logger.error("[Orders::ModifyService] Error modifying order #{@order.id}: #{error.message}")
      ExceptionNotifier.notify(error)
      raise
    end
  end
end
