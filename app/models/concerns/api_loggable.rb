# frozen_string_literal: true

module ApiLoggable
  extend ActiveSupport::Concern

  private

  # Wraps a RestClient::Request.execute call with API logging.
  #
  # @param method [Symbol] HTTP method (:get, :post, :put, :delete)
  # @param url [String] Request URL
  # @param endpoint [String] Logical endpoint name (e.g. "place_order")
  # @param headers [Hash] Request headers
  # @param payload [Hash, String, nil] Request body
  # @param timeout [Integer, nil] Request timeout
  # @param context [Hash] Additional context (order_id:, strategy_id:, correlation_id:, job_id:, tags:)
  # @return [RestClient::Response]
  def logged_request(method:, url:, endpoint:, headers: {}, payload: nil, timeout: nil, context: {})
    requested_at = Time.current
    start_time = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    request_args = { method: method, url: url, headers: headers }
    request_args[:payload] = payload if payload
    request_args[:timeout] = timeout if timeout

    api_response = RestClient::Request.execute(**request_args)

    duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start_time) * 1000).round(2)

    write_api_log(
      endpoint: endpoint,
      method: method,
      url: url,
      headers: headers,
      payload: payload,
      response_status: api_response.code,
      response_headers: api_response.headers,
      response_body: api_response.body,
      duration_ms: duration_ms,
      requested_at: requested_at,
      context: context
    )

    api_response
  rescue RestClient::ExceptionWithResponse => e
    duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start_time) * 1000).round(2)

    write_api_log(
      endpoint: endpoint,
      method: method,
      url: url,
      headers: headers,
      payload: payload,
      response_status: e.http_code,
      response_headers: e.response&.headers,
      response_body: e.http_body,
      duration_ms: duration_ms,
      requested_at: requested_at,
      error_class: e.class.name,
      error_message: e.message,
      context: context
    )

    raise
  rescue => e
    duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start_time) * 1000).round(2)

    write_api_log(
      endpoint: endpoint,
      method: method,
      url: url,
      headers: headers,
      payload: payload,
      duration_ms: duration_ms,
      requested_at: requested_at,
      error_class: e.class.name,
      error_message: e.message,
      context: context
    )

    raise
  end

  def write_api_log(endpoint:, method:, url:, headers:, payload:, duration_ms:, requested_at:, context:,
                    response_status: nil, response_headers: nil, response_body: nil,
                    error_class: nil, error_message: nil)
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

    filtered_headers = filter.filter(headers.stringify_keys)
    filtered_payload = payload.is_a?(Hash) ? filter.filter(payload.stringify_keys) : {}

    ApiLog.create(
      direction: "outgoing",
      service: "zerodha",
      endpoint: endpoint,
      request_method: method.to_s.upcase,
      request_url: url,
      request_headers: filtered_headers,
      request_body: filtered_payload,
      response_status: response_status,
      response_headers: response_headers.is_a?(Hash) ? response_headers : {},
      response_body: response_body.to_s,
      duration_ms: duration_ms,
      requested_at: requested_at,
      error_class: error_class,
      error_message: error_message,
      user_id: respond_to?(:log_user_id, true) ? log_user_id : nil,
      api_config_id: respond_to?(:log_api_config_id, true) ? log_api_config_id : nil,
      strategy_id: context[:strategy_id],
      order_id: context[:order_id],
      correlation_id: context[:correlation_id],
      job_id: context[:job_id],
      tags: context[:tags] || []
    )
  rescue => e
    Rails.logger.warn("[ApiLoggable] Failed to write API log: #{e.class} - #{e.message}")
  end
end
