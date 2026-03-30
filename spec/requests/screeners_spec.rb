require "rails_helper"

RSpec.describe "Screeners", type: :request do
  let(:user) { create(:user) }

  before do
    Rack::Attack.cache.store.clear
  end

  def sign_in(sign_in_user)
    post session_path, params: { email_address: sign_in_user.email_address, password: "ValidPassword123!" }
  end

  let(:valid_screener_params) do
    {
      screener: {
        name: "New Screener",
        raw_rules: "close('day', 1) > 100"
      }
    }
  end

  describe "POST /screeners" do
    context "when screener limit is reached" do
      before do
        sign_in(user)
        create(:screener, user: user)
      end

      it "returns unprocessable_content" do
        post screeners_path, params: valid_screener_params
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "includes limit alert in response" do
        post screeners_path, params: valid_screener_params
        expect(response.body).to include("Screener limit reached")
      end

      it "does not create a new screener" do
        expect {
          post screeners_path, params: valid_screener_params
        }.not_to change(Screener, :count)
      end
    end

    context "when under the screener limit" do
      before { sign_in(user) }

      it "creates the screener" do
        expect {
          post screeners_path, params: valid_screener_params
        }.to change(Screener, :count).by(1)
      end
    end
  end
end
