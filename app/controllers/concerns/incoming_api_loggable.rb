# frozen_string_literal: true

module IncomingApiLoggable
  extend ActiveSupport::Concern

  included do
    around_action :log_incoming_api_request
  end

  private

  def log_incoming_api_request
    requested_at = Time.current
    start_time = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    yield

    duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start_time) * 1000).round(2)

    write_incoming_api_log(
      requested_at: requested_at,
      duration_ms: duration_ms,
      response_status: response.status
    )
  rescue => e
    duration_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - start_time) * 1000).round(2)

    write_incoming_api_log(
      requested_at: requested_at,
      duration_ms: duration_ms,
      response_status: response.status,
      error_class: e.class.name,
      error_message: e.message
    )

    raise
  end

  def write_incoming_api_log(requested_at:, duration_ms:, response_status:, error_class: nil, error_message: nil)
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

    filtered_headers = filter.filter(incoming_request_headers)
    filtered_params = filter.filter(request.query_parameters.to_h)
    filtered_body = request_body_hash.present? ? filter.filter(request_body_hash) : {}

    ApiLog.create(
      direction: "incoming",
      service: incoming_log_service,
      endpoint: incoming_log_endpoint,
      request_method: request.request_method,
      request_url: request.original_url,
      request_headers: filtered_headers,
      request_body: filtered_body,
      request_params: filtered_params,
      response_status: response_status,
      response_body: response.body.to_s,
      duration_ms: duration_ms,
      requested_at: requested_at,
      user_id: incoming_log_user_id,
      api_config_id: incoming_log_api_config_id,
      ip_address: request.remote_ip,
      error_class: error_class,
      error_message: error_message
    )
  rescue => e
    Rails.logger.warn("[IncomingApiLoggable] Failed to write API log: #{e.class} - #{e.message}")
  end

  def incoming_request_headers
    headers = {}
    request.headers.each do |key, value|
      next unless key.start_with?("HTTP_") || %w[CONTENT_TYPE CONTENT_LENGTH].include?(key)

      header_name = key.sub(/^HTTP_/, "").downcase.tr("_", "-")
      headers[header_name] = value
    end
    headers
  end

  def request_body_hash
    @_request_body_hash ||= begin
      JSON.parse(request.raw_post)
    rescue JSON::ParserError, StandardError
      {}
    end
  end

  # Override in controllers for specific values
  def incoming_log_service
    "zerodha"
  end

  def incoming_log_endpoint
    action_name
  end

  def incoming_log_user_id
    params[:user_id]&.to_i
  end

  def incoming_log_api_config_id
    params[:api_config_id]&.to_i
  end
end
