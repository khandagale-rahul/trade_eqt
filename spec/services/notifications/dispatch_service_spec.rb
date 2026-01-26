require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe Notifications::DispatchService do
  describe '.call' do
    let(:user) { create(:user) }
    # Build notification without saving to avoid after_commit callback triggering dispatch
    let(:notification) do
      Notification.create!(recipient: user, notifiable: user, message: 'Test', type: 'Notification').tap do |n|
        # Reset job queue after creation since after_commit will have triggered
        Notifications::Telegram::SendJob.jobs.clear if defined?(Sidekiq::Testing)
      end
    end

    context 'when user has Telegram notifications enabled' do
      before do
        user.update!(telegram_notification_enabled: true, telegram_chat_id: '123456789')
      end

      it 'enqueues a Telegram send job' do
        Sidekiq::Testing.fake! do
          # Clear any jobs from notification creation
          Notifications::Telegram::SendJob.jobs.clear
          expect {
            described_class.call(notification: notification)
          }.to change(Notifications::Telegram::SendJob.jobs, :size).by(1)
        end
      end

      it 'passes the notification ID to the job' do
        Sidekiq::Testing.fake! do
          described_class.call(notification: notification)

          job = Notifications::Telegram::SendJob.jobs.last
          expect(job['args']).to eq([ notification.id ])
        end
      end
    end

    context 'when user has Telegram notifications disabled' do
      before do
        user.update!(telegram_notification_enabled: false, telegram_chat_id: nil)
      end

      it 'does not enqueue a job' do
        Sidekiq::Testing.fake! do
          expect {
            described_class.call(notification: notification)
          }.not_to change(Notifications::Telegram::SendJob.jobs, :size)
        end
      end
    end

    context 'when user has Telegram enabled but no chat_id' do
      before do
        user.update_columns(telegram_notification_enabled: true, telegram_chat_id: nil)
      end

      it 'does not enqueue a job' do
        Sidekiq::Testing.fake! do
          expect {
            described_class.call(notification: notification)
          }.not_to change(Notifications::Telegram::SendJob.jobs, :size)
        end
      end
    end

    context 'when recipient is not a User' do
      let(:notification) { create(:notification, recipient: nil) }

      it 'does not enqueue a job' do
        Sidekiq::Testing.fake! do
          expect {
            described_class.call(notification: notification)
          }.not_to change(Notifications::Telegram::SendJob.jobs, :size)
        end
      end
    end
  end
end
