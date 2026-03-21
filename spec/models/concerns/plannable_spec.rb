require "rails_helper"

RSpec.describe Plannable, type: :model do
  let!(:free_plan) { create(:plan, slug: "free", max_strategies: 1, max_screeners: 1) }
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
