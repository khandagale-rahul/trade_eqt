require "rails_helper"

RSpec.describe "Strategies", type: :request do
  let(:user) { create(:user) }
  let(:api_config) { create(:api_configuration, user: user) }

  before do
    Rack::Attack.cache.store.clear
  end

  def sign_in(sign_in_user)
    post session_path, params: { email_address: sign_in_user.email_address, password: "ValidPassword123!" }
  end

  let(:valid_strategy_params) do
    {
      strategy: {
        name: "New Strategy",
        entry_rule: "close('day', 1) > 100",
        exit_rule: "close('day', 1) < 50",
        pre_scan_type: "custom",
        product_type: "intraday",
        position_type: "long",
        quantity_mode: "fixed",
        pre_rule_execution_attributes: { instrument_ids: [] }
      }
    }
  end

  describe "POST /strategies" do
    context "when strategy limit is reached" do
      before do
        sign_in(user)
        create(:strategy, :custom, user: user)
      end

      it "returns unprocessable_content" do
        post strategies_path, params: valid_strategy_params
        expect(response).to have_http_status(:unprocessable_content)
      end

      it "includes limit alert in response" do
        post strategies_path, params: valid_strategy_params
        expect(response.body).to include("Strategy limit reached")
      end

      it "does not create a new strategy" do
        expect {
          post strategies_path, params: valid_strategy_params
        }.not_to change(Strategy, :count)
      end
    end

    context "when under the strategy limit" do
      before { sign_in(user) }

      it "creates the strategy" do
        expect {
          post strategies_path, params: valid_strategy_params
        }.to change(Strategy, :count).by(1)
      end
    end
  end

  describe "PATCH /strategies/:id/deploy" do
    context "when live strategy limit is reached" do
      let!(:live_strategy) { create(:strategy, :custom, :live, user: user, api_configuration: api_config) }
      let!(:draft_strategy) { create(:strategy, :custom, user: user) }

      before { sign_in(user) }

      it "redirects to strategies path" do
        patch deploy_strategy_path(draft_strategy), params: { mode: "live" }
        expect(response).to redirect_to(strategies_path)
      end

      it "includes limit alert in flash" do
        patch deploy_strategy_path(draft_strategy), params: { mode: "live" }
        follow_redirect!
        expect(response.body).to include("Live strategy limit reached")
      end

      it "does not change the strategy status" do
        expect {
          patch deploy_strategy_path(draft_strategy), params: { mode: "live" }
        }.not_to change { draft_strategy.reload.status }
      end
    end

    context "when simulation strategy limit is reached" do
      let!(:simulation_strategy) { create(:strategy, :custom, :simulation, user: user, api_configuration: api_config) }
      let!(:draft_strategy) { create(:strategy, :custom, user: user) }

      before { sign_in(user) }

      it "redirects to strategies path" do
        patch deploy_strategy_path(draft_strategy), params: { mode: "simulation" }
        expect(response).to redirect_to(strategies_path)
      end

      it "includes limit alert in flash" do
        patch deploy_strategy_path(draft_strategy), params: { mode: "simulation" }
        follow_redirect!
        expect(response.body).to include("Simulation strategy limit reached")
      end

      it "does not change the strategy status" do
        expect {
          patch deploy_strategy_path(draft_strategy), params: { mode: "simulation" }
        }.not_to change { draft_strategy.reload.status }
      end
    end
  end
end
