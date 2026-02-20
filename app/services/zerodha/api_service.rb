# frozen_string_literal: true

module Zerodha
  class ApiService
    include ApiLoggable

    BASE_URL = "https://api.kite.trade"
    INSTRUMENTS_PATH = "/instruments"

    attr_reader :response

    def initialize(api_key:, access_token:, user_id: nil, api_config_id: nil)
      @api_key = api_key
      @access_token = access_token
      @user_id = user_id
      @api_config_id = api_config_id
    end

    def instruments
      url = "#{BASE_URL}#{INSTRUMENTS_PATH}"

      @response = begin
        api_response = RestClient::Request.execute(
          method: :get,
          url: url,
          timeout: 40,
          headers: credentials.merge({ 'Content-Type': "application/json" })
        )

        { status: "success", data: api_response }
      rescue RestClient::ExceptionWithResponse => e
        log_api_error("instruments", e)
        { status: "failed", message: "Unable to fetch instruments. Please try again later." }
      rescue => e
        log_api_error("instruments", e)
        { status: "failed", message: "An unexpected error occurred." }
      end.with_indifferent_access

      nil
    end

    def historical_data(instrument_token:, interval:, from:, to:, oi:)
      params = {
        from: from.to_s,
        to: to.to_s,
        oi: oi
      }
      url = "#{BASE_URL}/instruments/historical/#{instrument_token}/#{interval}?#{URI.encode_www_form(params)}"
      @response = begin
        api_response = RestClient::Request.execute(
          method: :get,
          url: url,
          headers: credentials.merge({ 'Content-Type': "application/json" })
        )

        JSON.parse(api_response)
      rescue RestClient::ExceptionWithResponse => e
        log_api_error("historical_data", e)
        { status: "failed", message: "Unable to fetch historical data. Please try again later." }
      rescue => e
        log_api_error("historical_data", e)
        { status: "failed", message: "An unexpected error occurred." }
      end.with_indifferent_access

      nil
    end

    def quote_ltp(params)
      url = "#{BASE_URL}/quote/ltp?i=#{params[:i]}"

      @response = begin
        api_response = RestClient::Request.execute(
          method: :get,
          url: url,
          timeout: 40,
          headers: credentials.merge({ 'Content-Type': "application/json" })
        )

        JSON.parse(api_response)
      rescue RestClient::ExceptionWithResponse => e
        log_api_error("quote_ltp", e)
        { status: "failed", message: "Unable to fetch quote. Please try again later." }
      rescue => e
        log_api_error("quote_ltp", e)
        { status: "failed", message: "An unexpected error occurred." }
      end.with_indifferent_access

      nil
    end

    def quote(params)
      url = "#{BASE_URL}/quote?i=#{params[:i]}"

      @response = begin
        api_response = RestClient::Request.execute(
          method: :get,
          url: url,
          timeout: 40,
          headers: credentials.merge({ 'Content-Type': "application/json" })
        )

        JSON.parse(api_response)
      rescue RestClient::ExceptionWithResponse => e
        log_api_error("quote", e)
        { status: "failed", message: "Unable to fetch quote. Please try again later." }
      rescue => e
        log_api_error("quote", e)
        { status: "failed", message: "An unexpected error occurred." }
      end.with_indifferent_access

      nil
    end

    def place_order(params, context: {})
      url = "#{BASE_URL}/orders/#{params[:variety]}"

      @response = begin
        api_response = logged_request(
          method: :post,
          url: url,
          endpoint: "place_order",
          headers: credentials.merge({ 'Content-Type': "application/json" }),
          payload: params,
          timeout: 5,
          context: context
        )

        JSON.parse(api_response)
      rescue RestClient::ExceptionWithResponse => e
        log_api_error("place_order", e)
        { status: "failed", message: extract_error_message(e) || "Unable to place order. Please try again later." }
      rescue => e
        log_api_error("place_order", e)
        { status: "failed", message: "An unexpected error occurred." }
      end.with_indifferent_access

      nil
    end

    def get_all_orders(context: {})
      url = "#{BASE_URL}/orders"

      @response = begin
        api_response = logged_request(
          method: :get,
          url: url,
          endpoint: "get_all_orders",
          headers: credentials.merge({ 'Content-Type': "application/json" }),
          timeout: 5,
          context: context
        )

        JSON.parse(api_response)
      rescue RestClient::ExceptionWithResponse => e
        log_api_error("get_all_orders", e)
        { status: "failed", message: "Unable to fetch orders. Please try again later." }
      rescue => e
        log_api_error("get_all_orders", e)
        { status: "failed", message: "An unexpected error occurred." }
      end.with_indifferent_access

      nil
    end

    def get_order_detail(order_id, context: {})
      url = "#{BASE_URL}/orders/#{order_id}"

      @response = begin
        api_response = logged_request(
          method: :get,
          url: url,
          endpoint: "get_order_detail",
          headers: credentials.merge({ 'Content-Type': "application/json" }),
          timeout: 40,
          context: context
        )

        JSON.parse(api_response)
      rescue RestClient::ExceptionWithResponse => e
        log_api_error("get_order_detail", e)
        { status: "failed", message: "Unable to fetch order details. Please try again later." }
      rescue => e
        log_api_error("get_order_detail", e)
        { status: "failed", message: "An unexpected error occurred." }
      end.with_indifferent_access

      nil
    end

    def get_order_trades(order_id, context: {})
      url = "#{BASE_URL}/orders/#{order_id}/trades"

      @response = begin
        api_response = logged_request(
          method: :get,
          url: url,
          endpoint: "get_order_trades",
          headers: credentials.merge({ 'Content-Type': "application/json" }),
          timeout: 10,
          context: context
        )

        JSON.parse(api_response)
      rescue RestClient::ExceptionWithResponse => e
        log_api_error("get_order_trades", e)
        { status: "failed", message: "Unable to fetch order trades. Please try again later." }
      rescue => e
        log_api_error("get_order_trades", e)
        { status: "failed", message: "An unexpected error occurred." }
      end.with_indifferent_access

      nil
    end

    def modify_order(params, context: {})
      url = "#{BASE_URL}/orders/#{params[:variety]}/#{params[:order_id]}"

      @response = begin
        api_response = logged_request(
          method: :put,
          url: url,
          endpoint: "modify_order",
          headers: credentials.merge({ 'Content-Type': "application/json" }),
          payload: params,
          context: context
        )

        JSON.parse(api_response)
      rescue RestClient::ExceptionWithResponse => e
        log_api_error("modify_order", e)
        { status: "failed", message: extract_error_message(e) || "Unable to modify order. Please try again later." }
      rescue => e
        log_api_error("modify_order", e)
        { status: "failed", message: "An unexpected error occurred." }
      end.with_indifferent_access

      nil
    end

    def cancel_order(params, context: {})
      url = "#{BASE_URL}/orders/#{params[:variety]}/#{params[:order_id]}"

      @response = begin
        api_response = logged_request(
          method: :delete,
          url: url,
          endpoint: "cancel_order",
          headers: credentials.merge({ 'Content-Type': "application/json" }),
          context: context
        )

        JSON.parse(api_response)
      rescue RestClient::ExceptionWithResponse => e
        log_api_error("cancel_order", e)
        { status: "failed", message: extract_error_message(e) || "Unable to cancel order. Please try again later." }
      rescue => e
        log_api_error("cancel_order", e)
        { status: "failed", message: "An unexpected error occurred." }
      end.with_indifferent_access

      nil
    end

    def get_positions(context: {})
      url = "#{BASE_URL}/portfolio/positions"

      @response = begin
        api_response = logged_request(
          method: :get,
          url: url,
          endpoint: "get_positions",
          headers: credentials.merge({ 'Content-Type': "application/json" }),
          timeout: 40,
          context: context
        )

        JSON.parse(api_response)
      rescue RestClient::ExceptionWithResponse => e
        log_api_error("get_positions", e)
        { status: "failed", message: "Unable to fetch positions. Please try again later." }
      rescue => e
        log_api_error("get_positions", e)
        { status: "failed", message: "An unexpected error occurred." }
      end.with_indifferent_access

      nil
    end

    def user_equity_margins(context: {})
      url = "#{BASE_URL}/user/margins/equity"

      @response = begin
        api_response = logged_request(
          method: :get,
          url: url,
          endpoint: "user_equity_margins",
          headers: credentials.merge({ 'Content-Type': "application/json" }),
          context: context
        )

        JSON.parse(api_response)
      rescue RestClient::ExceptionWithResponse => e
        log_api_error("user_equity_margins", e)
        { status: "failed", message: "Unable to fetch margins. Please try again later." }
      rescue => e
        log_api_error("user_equity_margins", e)
        { status: "failed", message: "An unexpected error occurred." }
      end.with_indifferent_access

      nil
    end

    def orders_charges(params, context: {})
      url = "#{BASE_URL}/charges/orders"

      @response = begin
        api_response = logged_request(
          method: :post,
          url: url,
          endpoint: "orders_charges",
          headers: credentials.merge({ 'Content-Type': "application/json" }),
          payload: params.to_json,
          timeout: 5,
          context: context
        )

        JSON.parse(api_response)
      rescue RestClient::ExceptionWithResponse => e
        log_api_error("orders_charges", e)
        { status: "failed", message: "Unable to calculate charges. Please try again later." }
      rescue => e
        log_api_error("orders_charges", e)
        { status: "failed", message: "An unexpected error occurred." }
      end.with_indifferent_access

      nil
    end

    def get_holdings
      url = "#{BASE_URL}/portfolio/holdings"

      @response = begin
        api_response = RestClient::Request.execute(
          method: :get,
          url: url,
          timeout: 40,
          headers: credentials.merge({ 'Content-Type': "application/json" })
        )

        JSON.parse(api_response)
      rescue RestClient::ExceptionWithResponse => e
        log_api_error("get_holdings", e)
        { status: "failed", message: "Unable to fetch holdings. Please try again later." }
      rescue => e
        log_api_error("get_holdings", e)
        { status: "failed", message: "An unexpected error occurred." }
      end.with_indifferent_access

      nil
    end

    private

    def log_user_id
      @user_id
    end

    def log_api_config_id
      @api_config_id
    end

    def credentials
      { "Authorization": "token #{@api_key}:#{@access_token}" }
    end

    def extract_error_message(exception)
      return unless exception.respond_to?(:http_body)
      JSON.parse(exception.http_body)["message"]
    rescue JSON::ParserError
      nil
    end

    def log_api_error(method_name, exception)
      error_details = {
        method: method_name,
        exception_class: exception.class.name,
        message: exception.message
      }

      if exception.respond_to?(:http_body)
        error_details[:http_body] = exception.http_body
        error_details[:http_code] = exception.http_code
      end

      Rails.logger.error("[Zerodha API Error] #{error_details.to_json}")
      Sentry.capture_exception(exception, extra: error_details) if defined?(Sentry)
    end
  end
end
