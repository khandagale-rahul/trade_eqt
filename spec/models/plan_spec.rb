require "rails_helper"

RSpec.describe Plan, type: :model do
  describe "validations" do
    subject { build(:plan) }

    it { is_expected.to validate_presence_of(:name) }
    it { is_expected.to validate_presence_of(:slug) }
    it { is_expected.to validate_uniqueness_of(:slug) }
    it { is_expected.to validate_numericality_of(:max_strategies).only_integer }
    it { is_expected.to validate_numericality_of(:max_live_strategies).only_integer }
    it { is_expected.to validate_numericality_of(:max_simulation_strategies).only_integer }
    it { is_expected.to validate_numericality_of(:max_screeners).only_integer }
    it { is_expected.to validate_numericality_of(:max_api_configurations).only_integer }
    it { is_expected.to validate_numericality_of(:max_orders_per_day).only_integer }
    it { is_expected.to validate_numericality_of(:historical_data_days).only_integer }
    it { is_expected.to validate_numericality_of(:max_screener_scans).only_integer }
    it { is_expected.to validate_numericality_of(:max_screener_scan_interval).only_integer }
  end

  describe "associations" do
    it { is_expected.to have_many(:subscriptions).dependent(:restrict_with_error) }
  end

  describe "scopes" do
    let!(:active_plan) { create(:plan, slug: "active-plan", active: true) }
    let!(:inactive_plan) { create(:plan, slug: "inactive-plan", active: false) }

    describe ".active" do
      it "returns only active plans" do
        expect(Plan.active).to include(active_plan)
        expect(Plan.active).not_to include(inactive_plan)
      end
    end

    describe ".ordered" do
      let!(:plan_b) { create(:plan, slug: "plan-b", sort_order: 2) }
      let!(:plan_a) { create(:plan, slug: "plan-a", sort_order: 1) }

      it "returns plans sorted by sort_order" do
        ordered = Plan.ordered.to_a
        expect(ordered.index(plan_a)).to be < ordered.index(plan_b)
      end
    end
  end

  describe ".free" do
    it "returns the free plan" do
      free = create(:plan, slug: "free")
      expect(Plan.free).to eq(free)
    end

    it "raises if free plan does not exist" do
      expect { Plan.free }.to raise_error(ActiveRecord::RecordNotFound)
    end
  end

  describe "#unlimited_strategies?" do
    it "returns true when max_strategies is -1" do
      plan = build(:plan, :enterprise)
      expect(plan.unlimited_strategies?).to be true
    end

    it "returns false when max_strategies is a positive number" do
      plan = build(:plan)
      expect(plan.unlimited_strategies?).to be false
    end
  end

  describe "#unlimited_live_strategies?" do
    it "returns true when max_live_strategies is -1" do
      expect(build(:plan, :enterprise).unlimited_live_strategies?).to be true
    end

    it "returns false when max_live_strategies is a positive number" do
      expect(build(:plan).unlimited_live_strategies?).to be false
    end
  end

  describe "#unlimited_simulation_strategies?" do
    it "returns true when max_simulation_strategies is -1" do
      expect(build(:plan, :enterprise).unlimited_simulation_strategies?).to be true
    end

    it "returns false when max_simulation_strategies is a positive number" do
      expect(build(:plan).unlimited_simulation_strategies?).to be false
    end
  end

  describe "#unlimited_screeners?" do
    it "returns true when max_screeners is -1" do
      plan = build(:plan, :enterprise)
      expect(plan.unlimited_screeners?).to be true
    end

    it "returns false when max_screeners is a positive number" do
      plan = build(:plan)
      expect(plan.unlimited_screeners?).to be false
    end
  end

  describe "#unlimited_api_configurations?" do
    it "returns true when max_api_configurations is -1" do
      expect(build(:plan, :enterprise).unlimited_api_configurations?).to be true
    end

    it "returns false when max_api_configurations is a positive number" do
      expect(build(:plan).unlimited_api_configurations?).to be false
    end
  end

  describe "#unlimited_orders_per_day?" do
    it "returns true when max_orders_per_day is -1" do
      expect(build(:plan, :enterprise).unlimited_orders_per_day?).to be true
    end

    it "returns false when max_orders_per_day is a positive number" do
      expect(build(:plan).unlimited_orders_per_day?).to be false
    end
  end

  describe "#unlimited_historical_data?" do
    it "returns true when historical_data_days is -1" do
      expect(build(:plan, :enterprise).unlimited_historical_data?).to be true
    end

    it "returns false when historical_data_days is a positive number" do
      expect(build(:plan).unlimited_historical_data?).to be false
    end
  end

  describe "#unlimited_screener_scans?" do
    it "returns true when max_screener_scans is -1" do
      expect(build(:plan, :enterprise).unlimited_screener_scans?).to be true
    end

    it "returns false when max_screener_scans is a positive number" do
      expect(build(:plan).unlimited_screener_scans?).to be false
    end
  end
end
