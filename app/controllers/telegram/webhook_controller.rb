class Telegram::WebhookController < ApplicationController
  allow_unauthenticated_access
  skip_before_action :verify_authenticity_token

  def receive
    unless valid_secret_token?
      head :unauthorized
      return
    end

    Notifications::Telegram::WebhookHandler.call(update: webhook_params.to_h)
    head :ok
  rescue => e
    Rails.logger.error("[Telegram Webhook Error] #{e.message}")
    Sentry.capture_exception(e) if defined?(Sentry)
    head :ok  # Always return 200 to Telegram
  end

  private

  def valid_secret_token?
    params[:secret] == Rails.application.credentials.dig(:telegram, :webhook_secret)
  end

  def webhook_params
    params.expect(webhook: [
      :update_id,
      # :secret,
      message: [
        :message_id,
        :date,
        :text,
        { from: [ :id, :is_bot, :language_code ] },
        { chat: [ :id, :type ] }
      ]
    ])
  end
end
