# frozen_string_literal: true

module ExceptionNotifier
  BACKTRACE_LINES_STORED = 20
  BACKTRACE_LINES_SENT = 5

  def self.notify(exception, extra: {}, sentry: true)
    is_new = log_to_mongodb(exception.class.name, exception.message, exception.backtrace || [], extra)
    return unless is_new

    Sentry.capture_exception(exception, extra: extra) if sentry && defined?(Sentry)
    enqueue_telegram(exception.class.name, exception.message, backtrace_snippet(exception), extra)
  end

  def self.notify_message(message, level: :warning, extra: {}, sentry: true)
    is_new = log_to_mongodb("Message", message, [], extra)
    return unless is_new

    Sentry.capture_message(message, level: level, extra: extra) if sentry && defined?(Sentry)
    enqueue_telegram("Message", message, nil, extra)
  end

  # private module methods

  def self.log_to_mongodb(exception_class, exception_message, backtrace, extra)
    scope = ExceptionLog.where(
      exception_class: exception_class,
      exception_message: exception_message,
      date: Date.current
    )
    is_new = !scope.exists?

    now = Time.current
    scope.collection.update_one(
      scope.selector, # use Mongoid's already-mongoized filter
      {
        "$inc" => { count: 1 },
        "$setOnInsert" => {
          backtrace: (backtrace || []).first(BACKTRACE_LINES_STORED),
          extra: extra,
          source: (backtrace || []).first,
          environment: Rails.env,
          occurred_at: now,
          expires_at: now + ExceptionLog::RETENTION_DAYS.days,
          created_at: now,
          updated_at: now
        }
      },
      upsert: true
    )

    is_new
  rescue => e
    Rails.logger.warn("[ExceptionNotifier] Failed to log to MongoDB: #{e.class} - #{e.message}")
    true # proceed with Sentry/Telegram even if MongoDB fails
  end

  def self.enqueue_telegram(exception_class, exception_message, backtrace_snippet, extra)
    bot_token = Rails.application.credentials.dig(:telegram, :exception_bot_token)
    chat_id = Rails.application.credentials.dig(:telegram, :exception_chat_id)
    return if bot_token.blank? || chat_id.blank?

    Notifications::Telegram::ExceptionSendJob.perform_async(
      exception_class,
      exception_message,
      backtrace_snippet.to_s,
      extra.to_json
    )
  rescue => e
    Rails.logger.warn("[ExceptionNotifier] Failed to enqueue Telegram job: #{e.class} - #{e.message}")
  end

  def self.backtrace_snippet(exception)
    return nil if exception.backtrace.blank?

    exception.backtrace.first(BACKTRACE_LINES_SENT).join("\n")
  end
end
