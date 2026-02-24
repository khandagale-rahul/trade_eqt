class Notifications::Telegram::ApiService
  include Loggable

  TELEGRAM_API_BASE = "https://api.telegram.org/bot".freeze

  attr_reader :response

  def initialize(bot_token: Rails.application.credentials.dig(:telegram, :bot_token))
    @bot_token = bot_token
  end

  def send_message(chat_id:, text:, parse_mode: nil)
    validate_configuration!

    url = "#{TELEGRAM_API_BASE}#{@bot_token}/sendMessage"
    payload = { chat_id: chat_id, text: text }
    payload[:parse_mode] = parse_mode if parse_mode

    execute_request(:post, url, payload)
  end

  def set_webhook(url:, secret_token: nil)
    validate_configuration!

    api_url = "#{TELEGRAM_API_BASE}#{@bot_token}/setWebhook"
    payload = { url: url }
    payload[:secret_token] = secret_token if secret_token

    execute_request(:post, api_url, payload)
  end

  def delete_webhook
    validate_configuration!

    api_url = "#{TELEGRAM_API_BASE}#{@bot_token}/deleteWebhook"
    execute_request(:post, api_url, {})
  end

  def get_webhook_info
    validate_configuration!

    api_url = "#{TELEGRAM_API_BASE}#{@bot_token}/getWebhookInfo"
    execute_request(:get, api_url, nil)
  end

  private

  def execute_request(method, url, payload)
    @response = begin
      request_options = {
        method: method,
        url: url,
        timeout: 30,
        headers: { "Content-Type": "application/json" }
      }
      request_options[:payload] = payload.to_json if payload

      api_response = RestClient::Request.execute(**request_options)

      parsed = JSON.parse(api_response)
      { success: parsed["ok"], data: parsed["result"] }
    rescue RestClient::ExceptionWithResponse => e
      log_api_error(method.to_s, e)
      { success: false, error: parse_error_response(e) }
    rescue => e
      log_api_error(method.to_s, e)
      { success: false, error: "An unexpected error occurred." }
    end.with_indifferent_access

    @response
  end

  def validate_configuration!
    raise StandardError, "TELEGRAM_BOT_TOKEN is not configured" if @bot_token.blank?
  end

  def parse_error_response(exception)
    if exception.respond_to?(:http_body)
      parsed = JSON.parse(exception.http_body)
      parsed["description"] || "Telegram API error"
    else
      "Telegram API error"
    end
  rescue JSON::ParserError
    "Telegram API error"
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

    logger.error("[Telegram API Error] #{error_details.to_json}")
    Sentry.capture_exception(exception, extra: error_details) if defined?(Sentry)
  end
end
