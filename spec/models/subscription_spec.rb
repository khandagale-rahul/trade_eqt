require "rails_helper"

RSpec.describe Subscription, type: :model do
  describe "validations" do
    it { is_expected.to validate_presence_of(:started_at) }
  end

  describe "associations" do
    it { is_expected.to belong_to(:user) }
    it { is_expected.to belong_to(:plan) }
  end

  describe "enums" do
    it { is_expected.to define_enum_for(:status).with_values(active: 0, trialing: 1, expired: 2, cancelled: 3) }
  end

  describe "scopes" do
    let!(:plan) { create(:plan, slug: "free") }
    let!(:user) { create(:user) }
    let!(:active_sub) { user.subscriptions.find_by(status: :active) }
    let!(:trialing_sub) { create(:subscription, :trialing, user: user, plan: plan) }
    let!(:expired_sub) { create(:subscription, :expired, user: user, plan: plan) }
    let!(:cancelled_sub) { create(:subscription, :cancelled, user: user, plan: plan) }

    describe ".current" do
      it "includes active and trialing subscriptions" do
        current = Subscription.current
        expect(current).to include(active_sub, trialing_sub)
        expect(current).not_to include(expired_sub, cancelled_sub)
      end
    end
  end
end
