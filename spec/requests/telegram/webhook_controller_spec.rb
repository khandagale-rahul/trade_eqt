require 'rails_helper'

RSpec.describe "Telegram::WebhookController", type: :request do
  let(:webhook_secret) { "test_webhook_secret" }
  let(:bot_token) { "test_bot_token" }

  before do
    allow(Rails.application.credentials).to receive(:dig)
      .with(:telegram, :webhook_secret).and_return(webhook_secret)
    allow(Rails.application.credentials).to receive(:dig)
      .with(:telegram, :bot_username).and_return("TestBot")
    allow(Rails.application.credentials).to receive(:dig)
      .with(:telegram, :exception_bot_token).and_return(nil)
    allow(Rails.application.credentials).to receive(:dig)
      .with(:telegram, :exception_chat_id).and_return(nil)
    allow(Rails.application.credentials).to receive(:[])
      .with(:telegram_bot_token).and_return(bot_token)
  end

  describe "POST /telegram/webhook/:secret" do
    let(:chat_id) { 123456789 }
    let(:message_params) do
      {
        update_id: 123456,
        message: {
          message_id: 1,
          from: { id: chat_id, first_name: "Test" },
          chat: { id: chat_id, type: "private" },
          date: Time.current.to_i,
          text: "/start test_token"
        }
      }
    end

    context "with valid secret token" do
      it "returns 200 OK" do
        allow(Notifications::Telegram::WebhookHandler).to receive(:call)

        post "/telegram/webhook/#{webhook_secret}",
             params: message_params,
             as: :json

        expect(response).to have_http_status(:ok)
      end

      it "calls the webhook handler with update params" do
        expect(Notifications::Telegram::WebhookHandler).to receive(:call)
          .with(update: hash_including("message"))

        post "/telegram/webhook/#{webhook_secret}",
             params: message_params,
             as: :json
      end

      context "when handler raises an error" do
        before do
          allow(Notifications::Telegram::WebhookHandler).to receive(:call)
            .and_raise(StandardError.new("Test error"))
        end

        it "still returns 200 OK" do
          post "/telegram/webhook/#{webhook_secret}",
               params: message_params,
               as: :json

          expect(response).to have_http_status(:ok)
        end

        it "logs the error" do
          expect(Rails.logger).to receive(:error)
            .with("[Telegram Webhook Error] Test error")

          post "/telegram/webhook/#{webhook_secret}",
               params: message_params,
               as: :json
        end
      end
    end

    context "with invalid secret token" do
      it "returns 401 Unauthorized" do
        post "/telegram/webhook/invalid_secret",
             params: message_params,
             as: :json

        expect(response).to have_http_status(:unauthorized)
      end

      it "does not call the webhook handler" do
        expect(Notifications::Telegram::WebhookHandler).not_to receive(:call)

        post "/telegram/webhook/invalid_secret",
             params: message_params,
             as: :json
      end
    end

    context "without authentication" do
      it "does not require user authentication" do
        allow(Notifications::Telegram::WebhookHandler).to receive(:call)

        post "/telegram/webhook/#{webhook_secret}",
             params: message_params,
             as: :json

        expect(response).not_to have_http_status(:redirect)
        expect(response).to have_http_status(:ok)
      end
    end
  end
end
