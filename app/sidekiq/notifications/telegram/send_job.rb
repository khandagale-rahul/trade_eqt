class Notifications::Telegram::SendJob
  include Sidekiq::Job

  queue_as :default
  sidekiq_options backtrace: true,
                  lock: :until_executed,
                  lock_args: :lock_args_method,
                  lock_timeout: 1.minutes.to_i,
                  on_conflict: { client: :log, server: :reject }

  def perform(notification_id)
    notification = Notification.find(notification_id)
    return if notification.sent?

    recipient = notification.recipient
    return unless recipient.is_a?(User) && recipient.telegram_notification_enabled?
    return if recipient.telegram_chat_id.blank?

    api_service = Notifications::Telegram::ApiService.new
    response = api_service.send_message(
      chat_id: recipient.telegram_chat_id,
      text: notification.message
    )

    notification.mark_as_sent! if response[:success]
  rescue ActiveRecord::RecordNotFound => e
    Rails.logger.warn("Telegram notification failed: Notification #{notification_id} not found")
  rescue => e
    Rails.logger.error("Telegram notification #{notification_id} failed: #{e.message}")
    Sentry.capture_exception(e) if defined?(Sentry)
    raise
  end

  # Only notification_id determines uniqueness
  def self.lock_args_method(notification_id)
    [ notification_id ]
  end
end
