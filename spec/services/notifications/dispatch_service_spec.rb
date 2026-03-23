require 'rails_helper'
require 'sidekiq/testing'

RSpec.describe Notifications::DispatchService do
  describe '.call' do
    let(:user) { create(:user) }

    context 'when user has Telegram notifications enabled' do
      before do
        user.update!(telegram_notification_enabled: true, telegram_chat_id: '123456789')
      end

      it 'enqueues a Telegram send job' do
        # Use insert_all to bypass all callbacks including after_commit
        result = Notification.insert_all([ {
          recipient_type: 'User',
          recipient_id: user.id,
          notifiable_type: 'User',
          notifiable_id: user.id,
          message: 'Test',
          type: 'Notification',
          public_uid: SecureRandom.hex(8),
          created_at: Time.current,
          updated_at: Time.current
        } ], returning: [ :id ])
        notification = Notification.find(result.rows.first.first)

        Sidekiq::Testing.fake! do
          Notifications::Telegram::SendJob.jobs.clear

          expect {
            described_class.call(notification: notification)
          }.to change(Notifications::Telegram::SendJob.jobs, :size).by(1)
        end
      end

      it 'passes the notification ID to the job' do
        # Use insert_all to bypass all callbacks including after_commit
        result = Notification.insert_all([ {
          recipient_type: 'User',
          recipient_id: user.id,
          notifiable_type: 'User',
          notifiable_id: user.id,
          message: 'Test',
          type: 'Notification',
          public_uid: SecureRandom.hex(8),
          created_at: Time.current,
          updated_at: Time.current
        } ], returning: [ :id ])
        notification = Notification.find(result.rows.first.first)

        Sidekiq::Testing.fake! do
          Notifications::Telegram::SendJob.jobs.clear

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
          notification = Notification.create!(recipient: user, notifiable: user, message: 'Test', type: 'Notification')
          Notifications::Telegram::SendJob.jobs.clear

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
          notification = Notification.create!(recipient: user, notifiable: user, message: 'Test', type: 'Notification')
          Notifications::Telegram::SendJob.jobs.clear

          expect {
            described_class.call(notification: notification)
          }.not_to change(Notifications::Telegram::SendJob.jobs, :size)
        end
      end
    end

    context 'when recipient is not a User' do
      it 'does not enqueue a job' do
        Sidekiq::Testing.fake! do
          notification = create(:notification, recipient: nil)

          expect {
            described_class.call(notification: notification)
          }.not_to change(Notifications::Telegram::SendJob.jobs, :size)
        end
      end
    end
  end
end
