require 'rails_helper'

RSpec.describe Notifications::Telegram::ApiService do
  let(:bot_token) { 'test_bot_token_123' }

  subject { described_class.new(bot_token: bot_token) }

  describe '#send_message' do
    let(:chat_id) { '123456789' }
    let(:text) { 'Test notification message' }

    context 'when request succeeds' do
      let(:response_body) do
        {
          ok: true,
          result: {
            message_id: 123,
            chat: { id: chat_id.to_i },
            text: text
          }
        }.to_json
      end

      before do
        stub_request(:post, "https://api.telegram.org/bot#{bot_token}/sendMessage")
          .with(
            body: { chat_id: chat_id, text: text }.to_json,
            headers: { 'Content-Type' => 'application/json' }
          )
          .to_return(status: 200, body: response_body)
      end

      it 'returns success response' do
        result = subject.send_message(chat_id: chat_id, text: text)

        expect(result[:success]).to be true
        expect(result[:data][:message_id]).to eq(123)
      end

      it 'sets the response attribute' do
        subject.send_message(chat_id: chat_id, text: text)

        expect(subject.response[:success]).to be true
      end
    end

    context 'when parse_mode is provided' do
      let(:response_body) { { ok: true, result: { message_id: 123 } }.to_json }

      before do
        stub_request(:post, "https://api.telegram.org/bot#{bot_token}/sendMessage")
          .with(
            body: { chat_id: chat_id, text: text, parse_mode: 'HTML' }.to_json,
            headers: { 'Content-Type' => 'application/json' }
          )
          .to_return(status: 200, body: response_body)
      end

      it 'includes parse_mode in the request' do
        result = subject.send_message(chat_id: chat_id, text: text, parse_mode: 'HTML')

        expect(result[:success]).to be true
      end
    end

    context 'when request fails with HTTP error' do
      before do
        stub_request(:post, "https://api.telegram.org/bot#{bot_token}/sendMessage")
          .to_return(
            status: 400,
            body: { ok: false, description: 'Bad Request: chat not found' }.to_json
          )
      end

      it 'returns failure response with error message' do
        result = subject.send_message(chat_id: chat_id, text: text)

        expect(result[:success]).to be false
        expect(result[:error]).to eq('Bad Request: chat not found')
      end

      it 'logs the API error' do
        expect(Rails.logger).to receive(:error).with(/Telegram API Error/)

        subject.send_message(chat_id: chat_id, text: text)
      end
    end

    context 'when request fails with network error' do
      before do
        stub_request(:post, "https://api.telegram.org/bot#{bot_token}/sendMessage")
          .to_raise(StandardError.new('Connection refused'))
      end

      it 'returns failure response with generic error message' do
        result = subject.send_message(chat_id: chat_id, text: text)

        expect(result[:success]).to be false
        expect(result[:error]).to eq('An unexpected error occurred.')
      end
    end

    context 'when bot token is not configured' do
      subject { described_class.new(bot_token: nil) }

      it 'raises StandardError' do
        expect {
          subject.send_message(chat_id: chat_id, text: text)
        }.to raise_error(StandardError, 'TELEGRAM_BOT_TOKEN is not configured')
      end
    end

    context 'when bot token is empty string' do
      subject { described_class.new(bot_token: '') }

      it 'raises StandardError' do
        expect {
          subject.send_message(chat_id: chat_id, text: text)
        }.to raise_error(StandardError, 'TELEGRAM_BOT_TOKEN is not configured')
      end
    end
  end

  describe '#set_webhook' do
    let(:webhook_url) { 'https://example.com/telegram/webhook/secret' }

    context 'when request succeeds' do
      let(:response_body) do
        { ok: true, result: true, description: 'Webhook was set' }.to_json
      end

      before do
        stub_request(:post, "https://api.telegram.org/bot#{bot_token}/setWebhook")
          .with(
            body: { url: webhook_url }.to_json,
            headers: { 'Content-Type' => 'application/json' }
          )
          .to_return(status: 200, body: response_body)
      end

      it 'returns success response' do
        result = subject.set_webhook(url: webhook_url)

        expect(result[:success]).to be true
      end
    end

    context 'when secret_token is provided' do
      let(:secret_token) { 'my_secret' }
      let(:response_body) { { ok: true, result: true }.to_json }

      before do
        stub_request(:post, "https://api.telegram.org/bot#{bot_token}/setWebhook")
          .with(
            body: { url: webhook_url, secret_token: secret_token }.to_json,
            headers: { 'Content-Type' => 'application/json' }
          )
          .to_return(status: 200, body: response_body)
      end

      it 'includes secret_token in the request' do
        result = subject.set_webhook(url: webhook_url, secret_token: secret_token)

        expect(result[:success]).to be true
      end
    end

    context 'when request fails' do
      before do
        stub_request(:post, "https://api.telegram.org/bot#{bot_token}/setWebhook")
          .to_return(
            status: 400,
            body: { ok: false, description: 'Bad Request: bad webhook URL' }.to_json
          )
      end

      it 'returns failure response with error message' do
        result = subject.set_webhook(url: webhook_url)

        expect(result[:success]).to be false
        expect(result[:error]).to eq('Bad Request: bad webhook URL')
      end
    end
  end

  describe '#delete_webhook' do
    context 'when request succeeds' do
      let(:response_body) do
        { ok: true, result: true, description: 'Webhook was deleted' }.to_json
      end

      before do
        stub_request(:post, "https://api.telegram.org/bot#{bot_token}/deleteWebhook")
          .with(
            body: {}.to_json,
            headers: { 'Content-Type' => 'application/json' }
          )
          .to_return(status: 200, body: response_body)
      end

      it 'returns success response' do
        result = subject.delete_webhook

        expect(result[:success]).to be true
      end
    end

    context 'when request fails' do
      before do
        stub_request(:post, "https://api.telegram.org/bot#{bot_token}/deleteWebhook")
          .to_return(
            status: 400,
            body: { ok: false, description: 'Bad Request' }.to_json
          )
      end

      it 'returns failure response' do
        result = subject.delete_webhook

        expect(result[:success]).to be false
      end
    end
  end

  describe '#get_webhook_info' do
    context 'when request succeeds' do
      let(:response_body) do
        {
          ok: true,
          result: {
            url: 'https://example.com/webhook',
            has_custom_certificate: false,
            pending_update_count: 0
          }
        }.to_json
      end

      before do
        stub_request(:get, "https://api.telegram.org/bot#{bot_token}/getWebhookInfo")
          .with(headers: { 'Content-Type' => 'application/json' })
          .to_return(status: 200, body: response_body)
      end

      it 'returns success response with webhook info' do
        result = subject.get_webhook_info

        expect(result[:success]).to be true
        expect(result[:data]['url']).to eq('https://example.com/webhook')
        expect(result[:data]['pending_update_count']).to eq(0)
      end
    end

    context 'when request fails' do
      before do
        stub_request(:get, "https://api.telegram.org/bot#{bot_token}/getWebhookInfo")
          .to_return(
            status: 401,
            body: { ok: false, description: 'Unauthorized' }.to_json
          )
      end

      it 'returns failure response' do
        result = subject.get_webhook_info

        expect(result[:success]).to be false
        expect(result[:error]).to eq('Unauthorized')
      end
    end
  end
end
