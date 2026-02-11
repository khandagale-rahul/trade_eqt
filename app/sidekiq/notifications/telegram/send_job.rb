class Notifications::Telegram::SendJob
  include Sidekiq::Job
  include JobLoggable

  queue_as :default
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 1.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform(notification_id)
    log_job_start(notification_id: notification_id)
    start_time = Time.zone.now

    notification = Notification.find(notification_id)

    if notification.sent?
      job_logger.info({ message: "Notification already sent", notification_id: notification_id })
      return
    end

    recipient = notification.recipient
    unless recipient.is_a?(User) && recipient.telegram_notification_enabled?
      job_logger.info({ message: "Telegram notifications disabled for recipient", notification_id: notification_id, recipient_id: recipient.id })
      return
    end

    if recipient.telegram_chat_id.blank?
      job_logger.warn({ message: "Telegram chat ID missing for recipient", notification_id: notification_id, recipient_id: recipient.id })
      return
    end

    job_logger.info({ message: "Sending Telegram notification", notification_id: notification_id, recipient_id: recipient.id, chat_id: recipient.telegram_chat_id })

    api_service = Notifications::Telegram::ApiService.new
    response = api_service.send_message(
      chat_id: recipient.telegram_chat_id,
      text: notification.message
    )

    if response[:success]
      notification.mark_as_sent!
      job_logger.info({ message: "Notification sent successfully", notification_id: notification_id })
      log_job_end(start_time: start_time, status: "sent")
    else
      job_logger.error({ message: "Failed to send notification", notification_id: notification_id, error: response[:error] })
      log_job_end(start_time: start_time, status: "failed")
    end
  rescue ActiveRecord::RecordNotFound => e
    job_logger.warn({ message: "Notification not found", notification_id: notification_id })
  rescue => e
    log_job_error(e, notification_id: notification_id)
    Sentry.capture_exception(e) if defined?(Sentry)
    raise
  end

  # Only notification_id determines uniqueness
  def self.lock_args_method(notification_id)
    [ notification_id ]
  end
end
