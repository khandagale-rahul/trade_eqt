require "rails_helper"

RSpec.describe Plan, type: :model do
  describe "validations" do
    subject { build(:plan) }

    it { is_expected.to validate_presence_of(:name) }
    it { is_expected.to validate_presence_of(:slug) }
    it { is_expected.to validate_uniqueness_of(:slug) }
    it { is_expected.to validate_numericality_of(:max_strategies).only_integer }
    it { is_expected.to validate_numericality_of(:max_screeners).only_integer }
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
end
