class RuleExecutionNotification < Notification
  before_save :set_default_message, if: -> { message.blank? }

  private

  def set_default_message
    self.message = "A rule execution has occurred. Please check your dashboard for details."
  end
end
