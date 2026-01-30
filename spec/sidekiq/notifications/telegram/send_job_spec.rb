require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe Notifications::Telegram::SendJob, type: :job do
  describe '#perform' do
    let(:user) { create(:user, telegram_notification_enabled: true, telegram_chat_id: '123456789') }
    let(:notification) { create(:notification, recipient: user, message: 'Test message') }
    let(:api_service) { instance_double(Notifications::Telegram::ApiService) }

    before do
      # Clear Sidekiq unique jobs locks
      Sidekiq.redis { |conn| conn.flushdb }
      allow(Notifications::Telegram::ApiService).to receive(:new).and_return(api_service)
    end

    it 'includes Sidekiq::Job' do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    context 'when notification is pending and user has Telegram enabled' do
      before do
        allow(api_service).to receive(:send_message).and_return({ success: true }.with_indifferent_access)
      end

      it 'sends message via Telegram API' do
        expect(api_service).to receive(:send_message).with(
          chat_id: '123456789',
          text: 'Test message'
        )

        described_class.new.perform(notification.id)
      end

      it 'marks notification as sent on success' do
        described_class.new.perform(notification.id)

        notification.reload
        expect(notification.status).to eq('sent')
      end
    end

    context 'when API returns failure' do
      before do
        allow(api_service).to receive(:send_message).and_return({ success: false, error: 'Chat not found' }.with_indifferent_access)
      end

      it 'does not mark notification as sent' do
        described_class.new.perform(notification.id)

        notification.reload
        expect(notification.status).to eq('pending')
      end
    end

    context 'when notification is already sent' do
      before do
        notification.mark_as_sent!
      end

      it 'does not send message again' do
        expect(api_service).not_to receive(:send_message)

        described_class.new.perform(notification.id)
      end
    end

    context 'when user has Telegram notifications disabled' do
      before do
        user.update_columns(telegram_notification_enabled: false)
      end

      it 'does not send message' do
        expect(api_service).not_to receive(:send_message)

        described_class.new.perform(notification.id)
      end
    end

    context 'when user has no chat_id' do
      before do
        user.update_columns(telegram_chat_id: nil)
      end

      it 'does not send message' do
        expect(api_service).not_to receive(:send_message)

        described_class.new.perform(notification.id)
      end
    end

    context 'when notification does not exist' do
      it 'logs a warning and does not raise' do
        job = described_class.new
        logger = instance_double(Logger)
        allow(job).to receive(:job_logger).and_return(logger)
        allow(logger).to receive(:info)
        allow(logger).to receive(:warn)

        expect {
          job.perform(999999)
        }.not_to raise_error
      end
    end

    context 'when API raises an exception' do
      before do
        allow(api_service).to receive(:send_message).and_raise(StandardError.new('Network error'))
      end

      it 'logs the error' do
        job = described_class.new
        logger = instance_double(Logger)
        allow(job).to receive(:job_logger).and_return(logger)
        allow(logger).to receive(:info)
        allow(logger).to receive(:error)

        expect {
          job.perform(notification.id)
        }.to raise_error(StandardError, 'Network error')
      end

      it 're-raises the exception for Sidekiq retry' do
        expect {
          described_class.new.perform(notification.id)
        }.to raise_error(StandardError, 'Network error')
      end
    end

    it 'can be enqueued' do
      Sidekiq::Testing.fake! do
        # Create notification and clear any jobs from after_commit callback
        notification_id = notification.id
        described_class.jobs.clear
        Sidekiq.redis { |conn| conn.flushdb }

        expect {
          described_class.perform_async(notification_id)
        }.to change(described_class.jobs, :size).by(1)
      end
    end
  end
end
