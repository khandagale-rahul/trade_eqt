require 'rails_helper'

RSpec.describe Notifications::Telegram::WebhookHandler do
  let(:bot_token) { "test_bot_token" }
  let(:chat_id) { 123456789 }

  before do
    allow(Rails.application.credentials).to receive(:dig)
      .with(:telegram, :bot_token).and_return(bot_token)

    stub_request(:post, "https://api.telegram.org/bot#{bot_token}/sendMessage")
      .to_return(status: 200, body: { ok: true, result: { message_id: 1 } }.to_json)
  end

  describe ".call" do
    context "when update has no message" do
      let(:update) { { update_id: 123456 } }

      it "returns nil" do
        expect(described_class.call(update: update)).to be_nil
      end
    end

    context "when message is not a start command" do
      let(:update) do
        {
          update_id: 123456,
          message: {
            message_id: 1,
            chat: { id: chat_id },
            text: "Hello"
          }
        }
      end

      it "does not process the message" do
        expect(Notifications::Telegram::ApiService).not_to receive(:new)
        described_class.call(update: update)
      end
    end

    context "when message is /start without token" do
      let(:update) do
        {
          update_id: 123456,
          message: {
            message_id: 1,
            chat: { id: chat_id },
            text: "/start"
          }
        }
      end

      it "sends help message" do
        described_class.call(update: update)

        expect(WebMock).to have_requested(:post, "https://api.telegram.org/bot#{bot_token}/sendMessage")
          .with(body: hash_including(
            chat_id: chat_id,
            text: "To connect your account, use the connection link from your TradeEqt settings page."
          ))
      end
    end

    context "when message is /start with invalid token" do
      let(:update) do
        {
          update_id: 123456,
          message: {
            message_id: 1,
            chat: { id: chat_id },
            text: "/start invalid_token"
          }
        }
      end

      it "sends invalid token message" do
        described_class.call(update: update)

        expect(WebMock).to have_requested(:post, "https://api.telegram.org/bot#{bot_token}/sendMessage")
          .with(body: hash_including(
            chat_id: chat_id,
            text: "Invalid or expired link. Please generate a new connection link from TradeEqt."
          ))
      end
    end

    context "when message is /start with valid token" do
      let!(:user) { create(:user, telegram_connect_token: "valid_token") }
      let(:update) do
        {
          update_id: 123456,
          message: {
            message_id: 1,
            chat: { id: chat_id },
            text: "/start valid_token"
          }
        }
      end

      it "connects the user" do
        described_class.call(update: update)

        user.reload
        expect(user.telegram_chat_id).to eq(chat_id.to_s)
        expect(user.telegram_notification_enabled).to be true
        expect(user.telegram_connect_token).to be_nil
      end

      it "sends success message" do
        described_class.call(update: update)

        expect(WebMock).to have_requested(:post, "https://api.telegram.org/bot#{bot_token}/sendMessage")
          .with(body: hash_including(
            chat_id: chat_id,
            text: "Connected! You'll now receive notifications from TradeEqt."
          ))
      end
    end
  end
end
