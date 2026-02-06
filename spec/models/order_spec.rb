require "rails_helper"

RSpec.describe Order, type: :model do
  describe "associations" do
    it { is_expected.to belong_to(:user) }
    it { is_expected.to belong_to(:instrument) }
    it { is_expected.to belong_to(:api_configuration) }
    it { is_expected.to belong_to(:strategy).optional }
    it { is_expected.to belong_to(:strategies_execution).optional }
    it { is_expected.to belong_to(:rule_executions_instrument).optional }
    it { is_expected.to belong_to(:parent_order).optional }
    it { is_expected.to have_many(:child_orders) }
    it { is_expected.to have_many(:status_histories) }
    it { is_expected.to have_many(:trades) }
  end

  describe "validations" do
    subject { build(:order) }

    it { is_expected.to validate_presence_of(:transaction_type) }
    it { is_expected.to validate_presence_of(:order_type) }
    it { is_expected.to validate_presence_of(:product_type) }
    it { is_expected.to validate_presence_of(:quantity) }
    it { is_expected.to validate_presence_of(:exchange) }
    it { is_expected.to validate_numericality_of(:quantity).is_greater_than(0).only_integer }
    it { is_expected.to validate_length_of(:tag).is_at_most(20) }

    context "when order_type is LIMIT" do
      subject { build(:order, :limit) }

      it { is_expected.to validate_presence_of(:price) }
    end

    context "when order_type is SL" do
      subject { build(:order, :sl) }

      it { is_expected.to validate_presence_of(:price) }
      it { is_expected.to validate_presence_of(:trigger_price) }
    end

    context "when order_type is SL_M" do
      subject { build(:order, :sl_m) }

      it { is_expected.to validate_presence_of(:trigger_price) }
    end
  end

  describe "scopes" do
    describe ".active" do
      it "returns orders with pending, placed, open, or trigger_pending status" do
        pending_order = create(:order, status: "pending")
        placed_order = create(:order, :placed)
        open_order = create(:order, :open)
        completed_order = create(:order, :completed)
        rejected_order = create(:order, :rejected)

        expect(Order.active).to include(pending_order, placed_order, open_order)
        expect(Order.active).not_to include(completed_order, rejected_order)
      end
    end

    describe ".completed" do
      it "returns only completed orders" do
        completed_order = create(:order, :completed)
        pending_order = create(:order)

        expect(Order.completed).to eq([ completed_order ])
      end
    end

    describe ".today" do
      it "returns only orders created today" do
        today_order = create(:order)
        yesterday_order = create(:order, created_at: 1.day.ago)

        expect(Order.today).to eq([ today_order ])
      end
    end
  end

  describe "instance methods" do
    describe "#fully_filled?" do
      it "returns true when filled_quantity equals quantity" do
        order = build(:order, quantity: 10, filled_quantity: 10)
        expect(order).to be_fully_filled
      end

      it "returns false when filled_quantity is less than quantity" do
        order = build(:order, quantity: 10, filled_quantity: 5)
        expect(order).not_to be_fully_filled
      end
    end

    describe "#partially_filled?" do
      it "returns true when filled_quantity is positive but less than quantity" do
        order = build(:order, quantity: 10, filled_quantity: 5)
        expect(order).to be_partially_filled
      end

      it "returns false when filled_quantity is zero" do
        order = build(:order, quantity: 10, filled_quantity: 0)
        expect(order).not_to be_partially_filled
      end

      it "returns false when fully filled" do
        order = build(:order, quantity: 10, filled_quantity: 10)
        expect(order).not_to be_partially_filled
      end
    end

    describe "#broker_name" do
      it "returns the api_configuration api_name" do
        api_config = build(:api_configuration, api_name: :zerodha)
        order = build(:order, api_configuration: api_config)
        expect(order.broker_name).to eq("zerodha")
      end
    end
  end

  describe "callbacks" do
    describe "after status change" do
      it "creates a status history record" do
        order = create(:order)
        expect {
          order.update!(status: "placed", broker_order_id: "12345", placed_at: Time.current, status_changed_at: Time.current)
        }.to change { order.status_histories.count }.by(1)

        history = order.status_histories.last
        expect(history.from_status).to eq("pending")
        expect(history.to_status).to eq("placed")
      end
    end
  end
end
