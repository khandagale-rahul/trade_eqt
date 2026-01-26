require 'rails_helper'

RSpec.describe RuleExecutionNotification, type: :model do
  describe 'inheritance' do
    it 'inherits from Notification' do
      expect(described_class.superclass).to eq(Notification)
    end
  end

  describe 'callbacks' do
    describe '#set_default_message' do
      let(:user) { create(:user) }
      let(:rule_execution) do
        screener = Screener.new(user: user, name: 'Test Screener', raw_rules: 'close > 100')
        screener.save(validate: false)

        RuleExecution.create!(
          source: screener,
          executed_raw_rule: 'close > 100',
          system_tag: 'test'
        )
      end

      context 'when message is blank' do
        it 'sets a default message' do
          notification = described_class.new(
            notifiable: rule_execution,
            recipient: user,
            message: nil
          )
          notification.valid?
          notification.message = ''
          notification.save(validate: false)

          expect(notification.message).to eq("A rule execution has occurred. Please check your dashboard for details.")
        end
      end

      context 'when message is provided' do
        it 'does not override the provided message' do
          custom_message = "Custom notification message"
          notification = described_class.create!(
            notifiable: rule_execution,
            recipient: user,
            message: custom_message
          )

          expect(notification.message).to eq(custom_message)
        end
      end
    end
  end

  describe 'associations' do
    it { should belong_to(:recipient).optional }
    it { should belong_to(:notifiable) }
  end

  describe 'validations' do
    it { should validate_presence_of(:status) }
    it { should validate_presence_of(:message) }
  end
end
