require 'rails_helper'

RSpec.describe SidekiqAdminConstraint do
  let(:constraint) { described_class.new }
  let(:request) { double('request', cookie_jar: cookie_jar) }
  let(:cookie_jar) { double('cookie_jar', signed: signed_cookies) }

  describe '#matches?' do
    context 'with admin user session' do
      let(:admin) { create(:user, admin: true) }
      let(:session) { create(:session, user: admin) }
      let(:signed_cookies) { { session_id: session.id } }

      it 'returns true' do
        expect(constraint.matches?(request)).to be true
      end

      it 'allows access to Sidekiq dashboard' do
        expect(constraint.matches?(request)).to eq(true)
      end
    end

    context 'with non-admin user session' do
      let(:user) { create(:user, admin: false) }
      let(:session) { create(:session, user: user) }
      let(:signed_cookies) { { session_id: session.id } }

      it 'returns false' do
        expect(constraint.matches?(request)).to be false
      end

      it 'denies access to Sidekiq dashboard' do
        expect(constraint.matches?(request)).to eq(false)
      end
    end

    context 'with inactive admin user' do
      let!(:active_admin) { create(:user, admin: true, active: true) } # Need one active admin to pass validation
      let(:inactive_admin) { create(:user, admin: true, active: false) }
      let(:session) { create(:session, user: inactive_admin) }
      let(:signed_cookies) { { session_id: session.id } }

      it 'returns true (constraint only checks admin flag, not active status)' do
        # The constraint checks user && user.admin?
        # If user.active == false, user.admin? still returns true
        # Authentication layer should handle inactive users separately via authentication concern
        # For this constraint, an inactive admin's admin? still returns true
        expect(constraint.matches?(request)).to be true
      end
    end

    context 'without session cookie' do
      let(:signed_cookies) { {} }

      it 'returns false' do
        expect(constraint.matches?(request)).to be false
      end

      it 'denies access when no session exists' do
        expect(constraint.matches?(request)).to eq(false)
      end
    end

    context 'with invalid session_id' do
      let(:signed_cookies) { { session_id: 'nonexistent-session-id' } }

      it 'returns false when session not found' do
        expect(constraint.matches?(request)).to be false
      end

      it 'handles nil session gracefully' do
        expect { constraint.matches?(request) }.not_to raise_error
        expect(constraint.matches?(request)).to be false
      end
    end

    context 'with nil session_id' do
      let(:signed_cookies) { { session_id: nil } }

      it 'returns false' do
        expect(constraint.matches?(request)).to be false
      end
    end

    context 'with deleted session' do
      let(:admin) { create(:user, admin: true) }
      let(:session) { create(:session, user: admin) }
      let(:signed_cookies) { { session_id: session.id } }

      before do
        session.destroy
      end

      it 'returns false when session is deleted' do
        expect(constraint.matches?(request)).to be false
      end
    end

    context 'with regular user attempting Sidekiq access' do
      let(:user) { create(:user, admin: false) }
      let(:session) { create(:session, user: user) }
      let(:signed_cookies) { { session_id: session.id } }

      it 'prevents non-admin access' do
        expect(constraint.matches?(request)).to be false
      end
    end

    context 'edge cases' do
      context 'when user exists but session does not exist' do
        let(:signed_cookies) { { session_id: 99999 } }

        it 'returns false when session does not exist' do
          expect(constraint.matches?(request)).to be false
        end
      end
    end
  end
end
