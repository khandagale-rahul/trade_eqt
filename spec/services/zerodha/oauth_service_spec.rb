require 'rails_helper'

RSpec.describe Zerodha::OauthService do
  describe '.build_authorization_url' do
    it 'builds correct authorization URL' do
      url = described_class.build_authorization_url('test_api_key', nil)

      expect(url).to include('https://kite.zerodha.com/connect/login')
      expect(url).to include('api_key=test_api_key')
      expect(url).to include('v=3')
    end

    it 'includes state parameter when provided' do
      url = described_class.build_authorization_url('test_api_key', 'test_state')

      expect(url).to include('redirect_params=state%3Dtest_state')
    end

    it 'excludes state parameter when nil' do
      url = described_class.build_authorization_url('test_api_key', nil)

      expect(url).not_to include('redirect_params')
    end

    it 'excludes state parameter when blank' do
      url = described_class.build_authorization_url('test_api_key', '')

      expect(url).not_to include('redirect_params')
    end
  end

  describe '.exchange_token' do
    let(:api_key) { 'test_api_key' }
    let(:api_secret) { 'test_api_secret' }
    let(:request_token) { 'test_request_token' }

    context 'when request succeeds' do
      let(:response_body) do
        {
          status: 'success',
          data: {
            access_token: 'new_access_token',
            user_id: 'AB1234',
            user_name: 'Test User',
            user_shortname: 'TU'
          }
        }.to_json
      end

      before do
        stub_request(:post, "https://api.kite.trade/session/token")
          .to_return(status: 200, body: response_body)
      end

      it 'returns success with token data' do
        result = described_class.exchange_token(api_key, api_secret, request_token)

        expect(result[:success]).to be true
        expect(result[:access_token]).to eq('new_access_token')
        expect(result[:user_id]).to eq('AB1234')
        expect(result[:user_name]).to eq('Test User')
        expect(result[:user_shortname]).to eq('TU')
      end

      it 'sends correct checksum' do
        expected_checksum = Digest::SHA256.hexdigest("#{api_key}#{request_token}#{api_secret}")

        stub = stub_request(:post, "https://api.kite.trade/session/token")
          .with(body: hash_including('checksum' => expected_checksum))
          .to_return(status: 200, body: response_body)

        described_class.exchange_token(api_key, api_secret, request_token)

        expect(stub).to have_been_requested
      end
    end

    context 'when API returns error status' do
      let(:response_body) do
        { status: 'error', message: 'Invalid request token' }.to_json
      end

      before do
        stub_request(:post, "https://api.kite.trade/session/token")
          .to_return(status: 200, body: response_body)
      end

      it 'returns failure with error message' do
        result = described_class.exchange_token(api_key, api_secret, request_token)

        expect(result[:success]).to be false
        expect(result[:error]).to eq('Invalid request token')
      end
    end

    context 'when request fails with HTTP error' do
      before do
        stub_request(:post, "https://api.kite.trade/session/token")
          .to_return(status: 403, body: { message: 'Token expired' }.to_json)
      end

      it 'returns failure with HTTP error' do
        result = described_class.exchange_token(api_key, api_secret, request_token)

        expect(result[:success]).to be false
        expect(result[:error]).to include('Token expired')
      end
    end

    context 'when connection fails' do
      before do
        stub_request(:post, "https://api.kite.trade/session/token")
          .to_timeout
      end

      it 'returns failure with error message' do
        result = described_class.exchange_token(api_key, api_secret, request_token)

        expect(result[:success]).to be false
        expect(result[:error]).to be_present
      end
    end
  end

  describe '.calculate_expiry' do
    context 'before 6 AM' do
      it 'returns today 6 AM' do
        travel_to(Time.zone.local(2024, 1, 15, 5, 0, 0)) do
          expiry = described_class.calculate_expiry

          expect(expiry).to eq(Time.zone.local(2024, 1, 15, 6, 0, 0))
        end
      end
    end

    context 'at 6 AM' do
      it 'returns next day 6 AM' do
        travel_to(Time.zone.local(2024, 1, 15, 6, 0, 0)) do
          expiry = described_class.calculate_expiry

          expect(expiry).to eq(Time.zone.local(2024, 1, 16, 6, 0, 0))
        end
      end
    end

    context 'after 6 AM' do
      it 'returns next day 6 AM' do
        travel_to(Time.zone.local(2024, 1, 15, 10, 30, 0)) do
          expiry = described_class.calculate_expiry

          expect(expiry).to eq(Time.zone.local(2024, 1, 16, 6, 0, 0))
        end
      end
    end

    context 'late night' do
      it 'returns today 6 AM' do
        travel_to(Time.zone.local(2024, 1, 15, 2, 0, 0)) do
          expiry = described_class.calculate_expiry

          expect(expiry).to eq(Time.zone.local(2024, 1, 15, 6, 0, 0))
        end
      end
    end
  end
end
