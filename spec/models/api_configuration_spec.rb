require 'rails_helper'

RSpec.describe ApiConfiguration, type: :model do
  let!(:active_user) {
    create(:user, :admin, active: true)
  }

  describe 'associations' do
    it { should belong_to(:user) }
  end

  describe 'enums' do
    it { should define_enum_for(:api_name).with_values(zerodha: 1) }
  end

  describe 'validations' do
    let(:user) { create(:user) }
    subject { build(:api_configuration, user: user) }

    it { should validate_presence_of(:api_name) }
    it { should validate_presence_of(:api_key) }
    it { should validate_presence_of(:api_secret) }

    it 'validates uniqueness of api_name scoped to user_id' do
      create(:api_configuration, user: user, api_name: :zerodha, api_key: 'key1', api_secret: 'secret1')
      duplicate = build(:api_configuration, user: user, api_name: :zerodha, api_key: 'key2', api_secret: 'secret2')

      expect(duplicate).not_to be_valid
      expect(duplicate.errors[:api_name]).to include('has already been taken')
    end

    it 'allows same api_name for different users' do
      user2 = create(:user, email_address: 'user2@example.com')
      create(:api_configuration, user: user, api_name: :zerodha, api_key: 'key1', api_secret: 'secret1')
      config2 = build(:api_configuration, user: user2, api_name: :zerodha, api_key: 'key2', api_secret: 'secret2')

      expect(config2).to be_valid
    end
  end

  describe 'encryption' do
    it 'encrypts api_key' do
      config = create(:api_configuration, api_key: 'secret_key')
      expect(config.api_key).to eq('secret_key')
      expect(config.attributes_before_type_cast['api_key']).not_to eq('secret_key')
    end

    it 'encrypts api_secret' do
      config = create(:api_configuration, api_secret: 'secret_value')
      expect(config.api_secret).to eq('secret_value')
      expect(config.attributes_before_type_cast['api_secret']).not_to eq('secret_value')
    end

    it 'encrypts access_token' do
      config = create(:api_configuration, access_token: 'token_value')
      expect(config.access_token).to eq('token_value')
      expect(config.attributes_before_type_cast['access_token']).not_to eq('token_value')
    end
  end

  describe 'scopes' do
    describe '.active' do
      let(:user) { create(:user) }

      it 'includes configurations with valid tokens and authorization' do
        config = create(:api_configuration,
                       user: user,
                       oauth_authorized_at: Time.current,
                       access_token: 'valid_token',
                       token_expires_at: 1.hour.from_now)

        expect(ApiConfiguration.active).to include(config)
      end

      it 'excludes configurations with expired tokens' do
        config = create(:api_configuration,
                       user: user,
                       oauth_authorized_at: Time.current,
                       access_token: 'valid_token',
                       token_expires_at: 1.hour.ago)

        expect(ApiConfiguration.active).not_to include(config)
      end

      it 'excludes configurations without authorization' do
        config = create(:api_configuration,
                       user: user,
                       oauth_authorized_at: nil,
                       access_token: nil,
                       token_expires_at: 1.hour.from_now)

        expect(ApiConfiguration.active).not_to include(config)
      end
    end

    describe '.for_admin' do
      it 'includes configurations for active admin users' do
        admin_user = create(:user, :admin, active: true)
        config = create(:api_configuration, user: admin_user)

        expect(ApiConfiguration.for_admin).to include(config)
      end

      it 'excludes configurations for non-admin users' do
        regular_user = create(:user, admin: false, active: true)
        config = create(:api_configuration, user: regular_user)

        expect(ApiConfiguration.for_admin).not_to include(config)
      end

      it 'excludes configurations for inactive admin users' do
        inactive_admin = create(:user, :admin, :inactive)
        config = create(:api_configuration, user: inactive_admin)

        expect(ApiConfiguration.for_admin).not_to include(config)
      end

      it 'returns only admin configurations' do
        admin1 = create(:user, :admin, active: true)
        admin2 = create(:user, :admin, active: true)
        regular_user = create(:user, admin: false, active: true)

        admin_config1 = create(:api_configuration, user: admin1)
        admin_config2 = create(:api_configuration, user: admin2)
        create(:api_configuration, user: regular_user)

        expect(ApiConfiguration.for_admin).to contain_exactly(admin_config1, admin_config2)
      end
    end
  end

  describe '#oauth_authorized?' do
    it 'returns true when oauth_authorized_at and access_token are present' do
      config = build(:api_configuration,
                    oauth_authorized_at: Time.current,
                    access_token: 'token')
      expect(config.oauth_authorized?).to be true
    end

    it 'returns false when oauth_authorized_at is nil' do
      config = build(:api_configuration,
                    oauth_authorized_at: nil,
                    access_token: 'token')
      expect(config.oauth_authorized?).to be false
    end

    it 'returns false when access_token is nil' do
      config = build(:api_configuration,
                    oauth_authorized_at: Time.current,
                    access_token: nil)
      expect(config.oauth_authorized?).to be false
    end
  end

  describe '#token_expired?' do
    it 'returns true when token_expires_at is nil' do
      config = build(:api_configuration, token_expires_at: nil)
      expect(config.token_expired?).to be true
    end

    it 'returns true when token_expires_at is in the past' do
      config = build(:api_configuration, token_expires_at: 1.hour.ago)
      expect(config.token_expired?).to be true
    end

    it 'returns false when token_expires_at is in the future' do
      config = build(:api_configuration, token_expires_at: 1.hour.from_now)
      expect(config.token_expired?).to be false
    end
  end

  describe '#requires_reauthorization?' do
    it 'returns true when not authorized' do
      config = build(:api_configuration,
                    oauth_authorized_at: nil,
                    access_token: nil)
      expect(config.requires_reauthorization?).to be true
    end

    it 'returns true when token is expired' do
      config = build(:api_configuration,
                    oauth_authorized_at: Time.current,
                    access_token: 'token',
                    token_expires_at: 1.hour.ago)
      expect(config.requires_reauthorization?).to be true
    end

    it 'returns false when authorized and token is valid' do
      config = build(:api_configuration,
                    oauth_authorized_at: Time.current,
                    access_token: 'token',
                    token_expires_at: 1.hour.from_now)
      expect(config.requires_reauthorization?).to be false
    end
  end

  describe '#oauth_status' do
    it 'returns "Not Authorized" when not authorized' do
      config = build(:api_configuration, oauth_authorized_at: nil)
      expect(config.oauth_status).to eq('Not Authorized')
    end

    it 'returns "Token Expired" when token is expired' do
      config = build(:api_configuration,
                    oauth_authorized_at: Time.current,
                    access_token: 'token',
                    token_expires_at: 1.hour.ago)
      expect(config.oauth_status).to eq('Token Expired')
    end

    it 'returns "Authorized" when authorized and token is valid' do
      config = build(:api_configuration,
                    oauth_authorized_at: Time.current,
                    access_token: 'token',
                    token_expires_at: 1.hour.from_now)
      expect(config.oauth_status).to eq('Authorized')
    end
  end

  describe '#oauth_status_badge_class' do
    it 'returns "bg-secondary" when not authorized' do
      config = build(:api_configuration, oauth_authorized_at: nil)
      expect(config.oauth_status_badge_class).to eq('bg-secondary')
    end

    it 'returns "bg-danger" when token is expired' do
      config = build(:api_configuration,
                    oauth_authorized_at: Time.current,
                    access_token: 'token',
                    token_expires_at: 1.hour.ago)
      expect(config.oauth_status_badge_class).to eq('bg-danger')
    end

    it 'returns "bg-success" when authorized and token is valid' do
      config = build(:api_configuration,
                    oauth_authorized_at: Time.current,
                    access_token: 'token',
                    token_expires_at: 1.hour.from_now)
      expect(config.oauth_status_badge_class).to eq('bg-success')
    end
  end

  describe '#generate_postback_url' do
    let(:user) { create(:user) }

    context 'when broker_postback_base_url is configured' do
      before do
        allow(Rails.application.credentials).to receive(:broker_postback_base_url)
          .and_return('https://example.com/api')
      end

      it 'generates postback URL with user_id and config id' do
        config = create(:api_configuration, user: user, api_name: :zerodha)
        expected_url = "https://example.com/api/zerodha/postback/#{user.id}/#{config.id}"
        expect(config.generate_postback_url).to eq(expected_url)
      end
    end

    context 'when broker_postback_base_url is not configured' do
      before do
        allow(Rails.application.credentials).to receive(:broker_postback_base_url)
          .and_return(nil)
      end

      it 'returns nil' do
        config = create(:api_configuration, user: user)
        expect(config.generate_postback_url).to be_nil
      end
    end
  end
end
