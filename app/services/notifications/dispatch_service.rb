class Notifications::DispatchService
  def self.call(notification:)
    new(notification:).call
  end

  def initialize(notification:)
    @notification = notification
    @recipient = notification.recipient
  end

  def call
    return unless @recipient.is_a?(User)
    return unless @recipient.telegram_notification_enabled?
    return if @recipient.telegram_chat_id.blank?

    Notifications::Telegram::SendJob.perform_async(@notification.id)
  end
end
