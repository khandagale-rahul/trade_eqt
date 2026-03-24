# frozen_string_literal: true

class Notifications::Telegram::ExceptionSendJob
  include Sidekiq::Job
  include JobLoggable

  sidekiq_options queue: :default, backtrace: true

  MESSAGE_LIMIT = 4000

  def perform(exception_class, exception_message, backtrace_snippet, extra_json)
    log_job_start(exception_class: exception_class)
    start_time = Time.zone.now

    bot_token = Rails.application.credentials.dig(:telegram, :exception_bot_token)
    chat_id = Rails.application.credentials.dig(:telegram, :exception_chat_id)

    if bot_token.blank? || chat_id.blank?
      job_logger.warn({ message: "Exception bot credentials not configured, skipping" })
      return
    end

    text = format_message(exception_class, exception_message, backtrace_snippet, extra_json)

    api_service = Notifications::Telegram::ApiService.new(bot_token: bot_token)
    response = api_service.send_message(chat_id: chat_id, text: text)

    if response[:success]
      job_logger.info({ message: "Exception notification sent", exception_class: exception_class })
      log_job_end(start_time: start_time, status: "sent")
    else
      job_logger.error({ message: "Failed to send exception notification", exception_class: exception_class, error: response[:error] })
      log_job_end(start_time: start_time, status: "failed")
    end
  rescue => e
    log_job_error(e, exception_class: exception_class)
    # Do not re-raise — a failing exception notifier must never crash the process
  end

  private

  def format_message(exception_class, exception_message, backtrace_snippet, extra_json)
    parts = []
    parts << "[#{Rails.env.upcase}] Exception in TradeEqt"
    parts << ""
    parts << "Class: #{exception_class}"
    parts << "Message: #{exception_message}"

    if backtrace_snippet.present?
      parts << ""
      parts << "Backtrace:"
      backtrace_snippet.each_line { |line| parts << "  #{line.chomp}" }
    end

    if extra_json.present?
      parts << ""
      parts << "Context: #{extra_json}"
    end

    message = parts.join("\n")
    message.length > MESSAGE_LIMIT ? "#{message[0, MESSAGE_LIMIT]}..." : message
  end
end
