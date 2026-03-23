require "rails_helper"

RSpec.describe Plannable, type: :model do
  let!(:free_plan) { create(:plan, slug: "free", max_strategies: 1, max_live_strategies: 1, max_simulation_strategies: 1, max_screeners: 1, max_api_configurations: 1, max_orders_per_day: 5) }
  let!(:pro_plan) { create(:plan, :pro) }
  let!(:enterprise_plan) { create(:plan, :enterprise) }

  describe "#can_create_strategy?" do
    context "on free plan (limit: 1)" do
      let(:user) { create(:user) }

      it "returns true when under the limit" do
        expect(user.can_create_strategy?).to be true
      end

      it "returns false when at the limit" do
        create(:strategy, user: user)
        expect(user.can_create_strategy?).to be false
      end
    end

    context "on enterprise plan (unlimited)" do
      let(:user) { create(:user, :enterprise_plan) }

      it "returns true regardless of strategy count" do
        create_list(:strategy, 5, user: user)
        expect(user.can_create_strategy?).to be true
      end
    end
  end

  describe "#can_create_screener?" do
    context "on free plan (limit: 1)" do
      let(:user) { create(:user) }

      it "returns true when under the limit" do
        expect(user.can_create_screener?).to be true
      end

      it "returns false when at the limit" do
        create(:screener, user: user)
        expect(user.can_create_screener?).to be false
      end
    end

    context "on pro plan (limit: 10)" do
      let(:user) { create(:user, :pro_plan) }

      it "returns true when under the limit" do
        expect(user.can_create_screener?).to be true
      end
    end

    context "on enterprise plan (unlimited)" do
      let(:user) { create(:user, :enterprise_plan) }

      it "returns true regardless of screener count" do
        create_list(:screener, 15, user: user)
        expect(user.can_create_screener?).to be true
      end
    end
  end

  describe "#can_scan_screener? / #increment_screener_scan_count!" do
    let(:memory_cache) { ActiveSupport::Cache::MemoryStore.new }

    before { allow(Rails).to receive(:cache).and_return(memory_cache) }

    context "on free plan (limit: 5 scans per 60 minutes)" do
      let(:user) { create(:user) }

      it "returns true when no scans have occurred" do
        expect(user.can_scan_screener?).to be true
      end

      it "returns false when at the limit" do
        5.times { user.increment_screener_scan_count! }
        expect(user.can_scan_screener?).to be false
      end

      it "returns true when scans are in a different time window" do
        plan = user.current_plan
        past_window = (Time.now.to_i / (plan.max_screener_scan_interval * 60)) - 1
        Rails.cache.write("screener_scans:#{user.id}:#{past_window}", 5)
        expect(user.can_scan_screener?).to be true
      end
    end

    context "on enterprise plan (unlimited)" do
      let(:user) { create(:user, :enterprise_plan) }

      it "returns true regardless of scan count" do
        20.times { user.increment_screener_scan_count! }
        expect(user.can_scan_screener?).to be true
      end
    end
  end

  describe "#can_create_live_strategy?" do
    context "on free plan (limit: 1)" do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, user: user) }

      it "returns true when under the limit" do
        expect(user.can_create_live_strategy?).to be true
      end

      it "returns false when at the limit" do
        create(:strategy, :live, user: user, api_configuration: api_config)
        expect(user.can_create_live_strategy?).to be false
      end
    end

    context "on enterprise plan (unlimited)" do
      let(:user) { create(:user, :enterprise_plan) }
      let(:api_config) { create(:api_configuration, user: user) }

      it "returns true regardless of live strategy count" do
        create_list(:strategy, 5, :live, user: user, api_configuration: api_config)
        expect(user.can_create_live_strategy?).to be true
      end
    end
  end

  describe "#can_create_simulation_strategy?" do
    context "on free plan (limit: 1)" do
      let(:user) { create(:user) }
      let(:api_config) { create(:api_configuration, user: user) }

      it "returns true when under the limit" do
        expect(user.can_create_simulation_strategy?).to be true
      end

      it "returns false when at the limit" do
        create(:strategy, :simulation, user: user, api_configuration: api_config)
        expect(user.can_create_simulation_strategy?).to be false
      end
    end

    context "on enterprise plan (unlimited)" do
      let(:user) { create(:user, :enterprise_plan) }
      let(:api_config) { create(:api_configuration, user: user) }

      it "returns true regardless of simulation strategy count" do
        create_list(:strategy, 5, :simulation, user: user, api_configuration: api_config)
        expect(user.can_create_simulation_strategy?).to be true
      end
    end
  end

  describe "#can_create_api_configuration?" do
    context "on free plan (limit: 1)" do
      let(:user) { create(:user) }

      it "returns true when under the limit" do
        expect(user.can_create_api_configuration?).to be true
      end

      it "returns false when at the limit" do
        create(:api_configuration, user: user)
        expect(user.can_create_api_configuration?).to be false
      end
    end

    context "on enterprise plan (unlimited)" do
      let(:user) { create(:user, :enterprise_plan) }

      it "returns true regardless of api configuration count" do
        create(:api_configuration, user: user)
        expect(user.can_create_api_configuration?).to be true
      end
    end
  end

  describe "#can_place_order_today?" do
    context "on free plan (limit: 5)" do
      let(:user) { create(:user) }

      it "returns true when under the daily limit" do
        expect(user.can_place_order_today?).to be true
      end

      it "returns false when at the daily limit" do
        create_list(:order, 5, user: user)
        expect(user.can_place_order_today?).to be false
      end
    end

    context "on enterprise plan (unlimited)" do
      let(:user) { create(:user, :enterprise_plan) }

      it "returns true regardless of order count" do
        create_list(:order, 10, user: user)
        expect(user.can_place_order_today?).to be true
      end
    end
  end

  describe "notification delegation methods" do
    it "delegates notifications_enabled? to the current plan" do
      user = create(:user)
      expect(user.notifications_enabled?).to eq(user.current_plan.notifications_enabled)
    end

    it "delegates telegram_notifications_enabled? to the current plan" do
      user = create(:user, :pro_plan)
      expect(user.telegram_notifications_enabled?).to eq(user.current_plan.telegram_notifications_enabled)
    end

    it "delegates email_notifications_enabled? to the current plan" do
      user = create(:user, :pro_plan)
      expect(user.email_notifications_enabled?).to eq(user.current_plan.email_notifications_enabled)
    end

    it "delegates push_notifications_enabled? to the current plan" do
      user = create(:user, :enterprise_plan)
      expect(user.push_notifications_enabled?).to eq(user.current_plan.push_notifications_enabled)
    end
  end

  describe "#historical_data_days" do
    it "returns the plan's historical_data_days" do
      user = create(:user)
      expect(user.historical_data_days).to eq(user.current_plan.historical_data_days)
    end
  end

  describe "#on_free_plan?" do
    it "returns true for a free plan user" do
      user = create(:user)
      expect(user.on_free_plan?).to be true
    end

    it "returns false for a pro plan user" do
      user = create(:user, :pro_plan)
      expect(user.on_free_plan?).to be false
    end
  end

  describe "#on_plan?" do
    it "returns true when the user is on the specified plan" do
      user = create(:user, :pro_plan)
      expect(user.on_plan?(:pro)).to be true
    end

    it "returns false when the user is on a different plan" do
      user = create(:user)
      expect(user.on_plan?(:pro)).to be false
    end
  end
end
