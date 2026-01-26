require 'rails_helper'

RSpec.describe Notification, type: :model do
  describe 'associations' do
    it { should belong_to(:recipient).optional }
    it { should belong_to(:notifiable) }
  end

  describe 'validations' do
    it { should validate_presence_of(:status) }
    it { should validate_presence_of(:message) }
  end

  describe 'state machine', :skip_in_bulk do
    it 'has pending as initial state' do
      user = User.create!(
        email_address: 'test@example.com',
        password: 'ValidPassword123!',
        full_name: 'Test User'
      )

      notification = Notification.new(
        notifiable: user,
        recipient: user,
        message: "Test notification",
        type: "Notification"
      )

      expect(notification.status).to eq('pending')
    end

    it 'can transition from pending to sent' do
      user = User.create!(
        email_address: 'test2@example.com',
        password: 'ValidPassword123!',
        full_name: 'Test User'
      )

      notification = Notification.create!(
        notifiable: user,
        recipient: user,
        message: "Test notification",
        status: :pending,
        type: "Notification"
      )

      notification.mark_as_sent!
      expect(notification.status).to eq('sent')
    end
  end

  describe 'callbacks' do
    describe '#dispatch' do
      let(:user) do
        User.create!(
          email_address: 'dispatch_test@example.com',
          password: 'ValidPassword123!',
          full_name: 'Test User'
        )
      end

      it 'calls Notifications::DispatchService after create commit' do
        expect(Notifications::DispatchService).to receive(:call).with(notification: an_instance_of(Notification))

        Notification.create!(
          notifiable: user,
          recipient: user,
          message: "Test notification",
          type: "Notification"
        )
      end

      it 'does not call DispatchService on update' do
        notification = Notification.create!(
          notifiable: user,
          recipient: user,
          message: "Test notification",
          type: "Notification"
        )

        expect(Notifications::DispatchService).not_to receive(:call)

        notification.update!(message: "Updated message")
      end
    end
  end
end
