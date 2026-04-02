module Orders
  module Adapters
    class ZerodhaAdapter < Base
      include Loggable

      MAX_MODIFICATIONS = 28

      PRODUCT_MAP = {
        "intraday" => "MIS",
        "delivery" => "CNC",
        "normal" => "NRML"
      }.freeze

      ORDER_TYPE_MAP = {
        "market" => "MARKET",
        "limit" => "LIMIT",
        "sl" => "SL",
        "sl_m" => "SL-M"
      }.freeze

      MARKET_PROTECTION_ORDER_TYPES = ORDER_TYPE_MAP.values_at("market", "sl_m").freeze

      def place_order(order)
        payload = build_payload(order)

        api_client.place_order(payload, context: order_context(order))
        response = api_client.response

        if response[:status] == "success"
          {
            success: true,
            order_id: response.dig(:data, :order_id),
            raw_response: response
          }
        else
          {
            success: false,
            message: response[:message] || "Order placement failed",
            raw_response: response
          }
        end
      end

      def modify_order(order, params)
        payload = build_modify_payload(order, params)

        api_client.modify_order(payload, context: order_context(order))
        response = api_client.response

        if response[:status] == "success"
          { success: true, order_id: response.dig(:data, :order_id), raw_response: response }
        else
          { success: false, message: response[:message], raw_response: response }
        end
      end

      def cancel_order(order)
        payload = {
          variety: order.broker_params["variety"] || "regular",
          order_id: order.broker_order_id
        }

        api_client.cancel_order(payload, context: order_context(order))
        response = api_client.response

        if response[:status] == "success"
          { success: true, order_id: response.dig(:data, :order_id), raw_response: response }
        else
          { success: false, message: response[:message], raw_response: response }
        end
      end

      def fetch_trades(order)
        api_client.get_order_trades(order.broker_order_id, context: order_context(order))
        response = api_client.response

        if response[:status] == "success"
          trades = (response[:data] || []).map { |t| normalize_trade(t) }
          { success: true, trades: trades, raw_response: response }
        else
          { success: false, message: response[:message], raw_response: response }
        end
      end

      def find_order_by_tag(tag)
        api_client.get_all_orders(context: { tag_lookup: tag })
        response = api_client.response

        return nil unless response[:status] == "success"

        orders = response[:data] || []
        matched = orders.find { |o| o["tag"] == tag }

        return nil unless matched

        {
          order_id: matched["order_id"],
          status: matched["status"],
          raw_response: matched
        }
      rescue => e
        logger.error("[ZerodhaAdapter] find_order_by_tag failed for tag=#{tag}: #{e.message}")
        nil
      end

      def build_payload(order)
        mapped_order_type = ORDER_TYPE_MAP[order.order_type]
        payload = {
          variety: order.broker_params["variety"] || "regular",
          tradingsymbol: order.instrument.symbol,
          exchange: order.exchange.upcase,
          transaction_type: order.transaction_type.upcase,
          order_type: mapped_order_type,
          quantity: order.quantity,
          product: PRODUCT_MAP[order.product_type],
          price: order.price&.to_f,
          trigger_price: order.trigger_price&.to_f,
          validity: order.validity.upcase,
          disclosed_quantity: order.disclosed_quantity,
          tag: order.tag
        }

        if MARKET_PROTECTION_ORDER_TYPES.include?(mapped_order_type)
          payload[:market_protection] = -1
        end

        payload.compact
      end

      private

      def normalize_trade(trade_data)
        {
          reference_number: trade_data["trade_id"],
          exchange_reference_number: trade_data["exchange_trade_id"],
          quantity: trade_data["quantity"],
          price: trade_data["average_price"] || trade_data["price"],
          transaction_type: trade_data["transaction_type"],
          traded_at: trade_data["fill_timestamp"] || trade_data["exchange_timestamp"],
          broker_data: trade_data
        }
      end

      def build_modify_payload(order, params)
        order_type_value = params[:order_type] || order.order_type
        validity_value = params[:validity] || order.validity
        trigger_price = params.key?(:trigger_price) ? params[:trigger_price] : order.trigger_price
        mapped_order_type = ORDER_TYPE_MAP[order_type_value.to_s]

        payload = {
          variety: order.broker_params["variety"] || "regular",
          order_id: order.broker_order_id,
          quantity: params[:quantity] || order.quantity,
          price: params[:price] || order.price,
          trigger_price: trigger_price,
          order_type: mapped_order_type,
          validity: validity_value.upcase,
          disclosed_quantity: params[:disclosed_quantity] || order.disclosed_quantity
        }

        payload[:market_protection] = -1 if MARKET_PROTECTION_ORDER_TYPES.include?(mapped_order_type)

        payload.compact
      end

      def order_context(order)
        { order_id: order.id, strategy_id: order.strategy_id }
      end

      def api_client
        @api_client ||= Zerodha::ApiService.new(
          api_key: @api_config.api_key,
          access_token: @api_config.access_token,
          user_id: @api_config.user_id,
          api_config_id: @api_config.id
        )
      end
    end
  end
end
