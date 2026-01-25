module Notifications
  module Telegram
    class WebhookHandler
      def self.call(update:)
        new(update:).call
      end

      def initialize(update:)
        @update = update.with_indifferent_access
      end

      def call
        return unless message_update?

        handle_start_command if start_command?
      end

      private

      def message_update?
        @update[:message].present?
      end

      def start_command?
        text = @update.dig(:message, :text) || ""
        text.start_with?("/start")
      end

      def handle_start_command
        token = extract_token
        return send_help_message if token.blank?

        user = User.find_by(telegram_connect_token: token)
        return send_invalid_token_message if user.nil?

        connect_user(user)
        send_success_message
      end

      def extract_token
        text = @update.dig(:message, :text) || ""
        text.split(" ")[1]
      end

      def chat_id
        @update.dig(:message, :chat, :id)
      end

      def connect_user(user)
        user.update!(
          telegram_chat_id: chat_id.to_s,
          telegram_notification_enabled: true,
          telegram_connect_token: nil
        )
      end

      def send_success_message
        ApiService.new.send_message(
          chat_id: chat_id,
          text: "Connected! You'll now receive notifications from TradeEqt."
        )
      end

      def send_invalid_token_message
        ApiService.new.send_message(
          chat_id: chat_id,
          text: "Invalid or expired link. Please generate a new connection link from TradeEqt."
        )
      end

      def send_help_message
        ApiService.new.send_message(
          chat_id: chat_id,
          text: "To connect your account, use the connection link from your TradeEqt settings page."
        )
      end
    end
  end
end
