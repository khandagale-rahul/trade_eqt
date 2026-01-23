require 'rails_helper'

RSpec.describe Current, type: :model do
  describe 'CurrentAttributes' do
    it 'inherits from ActiveSupport::CurrentAttributes' do
      expect(Current.superclass).to eq(ActiveSupport::CurrentAttributes)
    end

    it 'has session attribute' do
      expect(Current).to respond_to(:session)
      expect(Current).to respond_to(:session=)
    end
  end

  describe '#user delegation' do
    let(:user) { create(:user) }
    let(:session) { Session.create(user: user) }

    it 'delegates user to session' do
      Current.session = session
      expect(Current.user).to eq(user)
    end

    it 'returns nil when session is nil' do
      Current.session = nil
      expect(Current.user).to be_nil
    end

    it 'handles session without user gracefully' do
      mock_session = double('session', user: nil)
      Current.session = mock_session
      expect(Current.user).to be_nil
    end
  end

  describe 'thread safety' do
    it 'isolates attributes per thread' do
      user1 = create(:user)
      user2 = create(:user, email_address: 'user2@example.com')
      session1 = Session.create(user: user1)
      session2 = Session.create(user: user2)

      Current.session = session1
      expect(Current.user).to eq(user1)

      thread = Thread.new do
        Current.session = session2
        expect(Current.user).to eq(user2)
      end
      thread.join

      expect(Current.user).to eq(user1)
    end
  end
end
