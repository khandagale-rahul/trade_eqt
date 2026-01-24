require 'rails_helper'

RSpec.describe Session, type: :model do
  describe 'associations' do
    it { should belong_to(:user) }
  end

  describe 'creating sessions' do
    let(:user) { create(:user) }

    it 'can create a session for a user' do
      session = Session.create(user: user)

      expect(session).to be_valid
      expect(session.user).to eq(user)
    end

    it 'can have multiple sessions for one user' do
      session1 = Session.create(user: user)
      session2 = Session.create(user: user)

      expect(user.sessions).to include(session1, session2)
    end
  end

  describe 'dependent destroy' do
    it 'destroys sessions when user is destroyed' do
      user = create(:user)
      session = Session.create(user: user)

      expect { user.destroy }.to change { Session.count }.by(-1)
    end
  end
end
