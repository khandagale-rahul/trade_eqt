require 'rails_helper'

RSpec.describe User, type: :model do
  describe 'associations' do
    it { should have_many(:sessions).dependent(:destroy) }
    it { should have_many(:api_configurations).dependent(:destroy) }
    it { should have_many(:screeners).dependent(:destroy) }
    it { should have_many(:strategies).dependent(:destroy) }
    it { should have_many(:notifications).dependent(:delete_all) }
  end

  describe 'validations' do
    subject { build(:user) }

    it { should validate_presence_of(:email_address) }
    it { should validate_uniqueness_of(:email_address).case_insensitive }
    it { should validate_presence_of(:full_name) }
    it { should have_secure_password }

    context 'email format' do
      it 'accepts valid email addresses' do
        valid_emails = [ 'user@example.com', 'test.user@example.co.uk', 'user+tag@example.com' ]
        valid_emails.each do |email|
          user = build(:user, email_address: email)
          expect(user).to be_valid
        end
      end

      it 'rejects invalid email addresses' do
        invalid_emails = [ 'invalid', 'user@', '@example.com', 'user @example.com' ]
        invalid_emails.each do |email|
          user = build(:user, email_address: email)
          expect(user).not_to be_valid
          expect(user.errors[:email_address]).to include('is invalid')
        end
      end
    end

    context 'email normalization' do
      it 'strips and downcases email addresses' do
        user = create(:user, email_address: '  USER@EXAMPLE.COM  ')
        expect(user.email_address).to eq('user@example.com')
      end
    end

    context 'password validation' do
      it 'requires minimum 8 characters' do
        user = build(:user, password: 'Short1!')
        expect(user).not_to be_valid
        expect(user.errors[:password]).to include('must be at least 8 characters')
      end

      it 'requires at least one uppercase letter' do
        user = build(:user, password: 'lowercase123!')
        expect(user).not_to be_valid
        expect(user.errors[:password]).to include('must include at least one uppercase letter, one lowercase letter, one number, and one special character (@$!%*?&#)')
      end

      it 'requires at least one lowercase letter' do
        user = build(:user, password: 'UPPERCASE123!')
        expect(user).not_to be_valid
        expect(user.errors[:password]).to include('must include at least one uppercase letter, one lowercase letter, one number, and one special character (@$!%*?&#)')
      end

      it 'requires at least one number' do
        user = build(:user, password: 'NoNumberHere!')
        expect(user).not_to be_valid
        expect(user.errors[:password]).to include('must include at least one uppercase letter, one lowercase letter, one number, and one special character (@$!%*?&#)')
      end

      it 'requires at least one special character' do
        user = build(:user, password: 'NoSpecial123')
        expect(user).not_to be_valid
        expect(user.errors[:password]).to include('must include at least one uppercase letter, one lowercase letter, one number, and one special character (@$!%*?&#)')
      end

      it 'accepts valid password' do
        user = build(:user, password: 'ValidPass123!')
        expect(user).to be_valid
      end

      it 'only validates password on creation or password change' do
        user = create(:user, password: 'ValidPass123!')
        user.full_name = 'New Name'
        expect(user).to be_valid
      end
    end

    context 'telegram notification settings' do
      it 'is valid when telegram_notification_enabled is false and telegram_chat_id is nil' do
        user = build(:user, telegram_notification_enabled: false, telegram_chat_id: nil)
        expect(user).to be_valid
      end

      it 'is valid when telegram_notification_enabled is true and telegram_chat_id is present' do
        user = build(:user, telegram_notification_enabled: true, telegram_chat_id: '123456789')
        expect(user).to be_valid
      end

      it 'is invalid when telegram_notification_enabled is true and telegram_chat_id is nil' do
        user = build(:user, telegram_notification_enabled: true, telegram_chat_id: nil)
        expect(user).not_to be_valid
        expect(user.errors[:telegram_chat_id]).to include('is required when Telegram notifications are enabled')
      end

      it 'is invalid when telegram_notification_enabled is true and telegram_chat_id is blank' do
        user = build(:user, telegram_notification_enabled: true, telegram_chat_id: '')
        expect(user).not_to be_valid
        expect(user.errors[:telegram_chat_id]).to include('is required when Telegram notifications are enabled')
      end
    end

    context 'admin deactivation' do
      it 'allows deactivating admin when another active admin exists' do
        create(:user, :admin, active: true)
        admin_to_deactivate = create(:user, :admin, active: true)

        admin_to_deactivate.active = false
        expect(admin_to_deactivate).to be_valid
      end

      it 'prevents deactivating the last active admin' do
        # Ensure no other admins exist
        User.where(admin: true).each(&:destroy)
        admin = create(:user, :admin, active: true)

        admin.active = false
        expect(admin).not_to be_valid
        expect(admin.errors[:base]).to include('At least one active admin user must exist')
      end

      it 'allows deactivating non-admin users freely' do
        user = create(:user, active: true)

        user.active = false
        expect(user).to be_valid
      end

      it 'allows updating admin without changing active status' do
        admin = create(:user, :admin, active: true)

        admin.full_name = 'Updated Name'
        expect(admin).to be_valid
      end

      it 'does not count inactive admins when checking for remaining admins' do
        # Ensure no other admins exist
        User.where(admin: true).each(&:destroy)
        inactive_admin = create(:user, :admin, active: true)
        last_active_admin = create(:user, :admin, active: true)

        # Deactivate first admin (allowed since second admin exists)
        inactive_admin.update!(active: false)

        # Now try to deactivate the last active admin (should fail)
        last_active_admin.active = false
        expect(last_active_admin).not_to be_valid
        expect(last_active_admin.errors[:base]).to include('At least one active admin user must exist')
      end
    end
  end

  describe '#oauth_user?' do
    it 'returns true when provider is set' do
      user = build(:user, :oauth)
      expect(user.oauth_user?).to be true
    end

    it 'returns false when provider is blank' do
      user = build(:user)
      expect(user.oauth_user?).to be false
    end
  end

  describe '.find_or_create_from_oauth' do
    let(:auth) do
      double(
        provider: "google_oauth2",
        uid: "google_uid_999",
        info: double(email: "oauth@example.com", name: "OAuth User")
      )
    end

    context 'when user already exists with matching provider and uid' do
      let!(:existing) { create(:user, :oauth, uid: "google_uid_999", email_address: "oauth@example.com") }

      it 'returns the existing user without creating a new one' do
        expect { User.find_or_create_from_oauth(auth) }.not_to change(User, :count)
        expect(User.find_or_create_from_oauth(auth)).to eq(existing)
      end
    end

    context 'when user exists with matching email but registered via email/password' do
      let!(:existing) { create(:user, email_address: "oauth@example.com") }

      it 'raises EmailPasswordAccountExists' do
        expect { User.find_or_create_from_oauth(auth) }.to raise_error(User::EmailPasswordAccountExists)
      end

      it 'does not modify the existing user' do
        begin
          User.find_or_create_from_oauth(auth)
        rescue User::EmailPasswordAccountExists
          nil
        end
        expect(existing.reload.provider).to be_nil
      end
    end

    context 'when no user exists' do
      it 'creates a new user' do
        expect { User.find_or_create_from_oauth(auth) }.to change(User, :count).by(1)
      end

      it 'creates user with correct attributes' do
        user = User.find_or_create_from_oauth(auth)

        expect(user.email_address).to eq("oauth@example.com")
        expect(user.full_name).to eq("OAuth User")
        expect(user.provider).to eq("google_oauth2")
        expect(user.uid).to eq("google_uid_999")
        expect(user.email_verified).to be true
        expect(user.password_digest).to be_nil
      end
    end
  end

  describe 'OAuth user password validation' do
    it 'can be created without a password when provider is set' do
      user = build(:user, :oauth)
      expect(user).to be_valid
    end

    it 'still requires password for non-OAuth users' do
      user = build(:user, password: nil)
      expect(user).not_to be_valid
    end
  end

  describe 'email verification token' do
    let(:user) { create(:user, :unverified) }

    it 'generates a token that can be used to find the user' do
      token = user.generate_token_for(:email_verification)
      found = User.find_by_token_for(:email_verification, token)
      expect(found).to eq(user)
    end

    it 'returns nil for an invalid token' do
      expect(User.find_by_token_for(:email_verification, "invalid")).to be_nil
    end

    it 'invalidates token after email_verified changes' do
      token = user.generate_token_for(:email_verification)
      user.update!(email_verified: true)
      expect(User.find_by_token_for(:email_verification, token)).to be_nil
    end
  end

  describe '#generate_telegram_connect_token!' do
    let(:user) { create(:user) }

    it 'generates and saves a unique token' do
      token = user.generate_telegram_connect_token!

      expect(token).to be_present
      expect(token.length).to be >= 32
      expect(user.reload.telegram_connect_token).to eq(token)
    end

    it 'generates different tokens each time' do
      token1 = user.generate_telegram_connect_token!
      token2 = user.generate_telegram_connect_token!

      expect(token1).not_to eq(token2)
    end
  end

  describe '#telegram_connect_url' do
    let(:user) { create(:user) }
    let(:bot_username) { 'TestBot' }

    before do
      allow(Rails.application.credentials).to receive(:dig)
        .with(:telegram, :bot_username).and_return(bot_username)
    end

    context 'when telegram_connect_token is present' do
      before do
        user.update!(telegram_connect_token: 'test_token_123')
      end

      it 'returns the telegram deep link' do
        expect(user.telegram_connect_url).to eq("https://t.me/#{bot_username}?start=test_token_123")
      end
    end

    context 'when telegram_connect_token is blank' do
      it 'returns nil' do
        expect(user.telegram_connect_url).to be_nil
      end
    end
  end

  describe '#disconnect_google!' do
    context 'when user has a password' do
      let(:user) do
        create(:user, :oauth).tap do |u|
          u.update_columns(password_digest: BCrypt::Password.create("ValidPass123!"))
          u.reload
        end
      end

      it 'clears provider and uid' do
        user.disconnect_google!
        user.reload

        expect(user.provider).to be_nil
        expect(user.uid).to be_nil
      end
    end

    context 'when user has no password (OAuth-only)' do
      let(:user) { create(:user, :oauth) }

      it 'raises an error' do
        expect { user.disconnect_google! }.to raise_error(RuntimeError, /password/)
      end
    end
  end

  describe '#disconnect_telegram!' do
    let(:user) do
      create(:user,
             telegram_chat_id: '123456789',
             telegram_notification_enabled: true,
             telegram_connect_token: 'some_token')
    end

    it 'clears all telegram fields' do
      user.disconnect_telegram!
      user.reload

      expect(user.telegram_chat_id).to be_nil
      expect(user.telegram_notification_enabled).to be false
      expect(user.telegram_connect_token).to be_nil
    end
  end
end
