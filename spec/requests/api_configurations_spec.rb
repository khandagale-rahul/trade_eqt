require "rails_helper"

RSpec.describe "ApiConfigurations", type: :request do
  let(:user) { create(:user) }

  before do
    Rack::Attack.cache.store.clear
  end

  def sign_in(sign_in_user)
    post session_path, params: { email_address: sign_in_user.email_address, password: "ValidPassword123!" }
  end

  let(:valid_api_configuration_params) do
    {
      api_configuration: {
        api_name: "zerodha",
        api_key: "test_key_123",
        api_secret: "test_secret_123"
      }
    }
  end

  describe "POST /api_configurations" do
    context "when broker connection limit is reached" do
      before do
        sign_in(user)
        create(:api_configuration, user: user)
      end

      it "returns unprocessable_content" do
        post api_configurations_path, params: valid_api_configuration_params
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "includes limit alert in response" do
        post api_configurations_path, params: valid_api_configuration_params
        expect(response.body).to include("Broker connection limit reached")
      end

      it "does not create a new api configuration" do
        expect {
          post api_configurations_path, params: valid_api_configuration_params
        }.not_to change(ApiConfiguration, :count)
      end
    end

    context "when under the broker connection limit" do
      before { sign_in(user) }

      it "creates the api configuration" do
        expect {
          post api_configurations_path, params: valid_api_configuration_params
        }.to change(ApiConfiguration, :count).by(1)
      end
    end
  end
end
