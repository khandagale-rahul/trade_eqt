require "rails_helper"

RSpec.describe Orders::StatusHistory, type: :model do
  describe "associations" do
    it { is_expected.to belong_to(:order) }
  end

  describe "validations" do
    it { is_expected.to validate_presence_of(:to_status) }
    it { is_expected.to validate_presence_of(:changed_at) }
  end

  describe "creation from order update" do
    it "is created when order status changes" do
      order = create(:order)

      expect {
        order.update!(status: "placed", broker_order_id: "12345", placed_at: Time.current, status_changed_at: Time.current)
      }.to change { described_class.count }.by(1)

      history = order.status_histories.last
      expect(history.from_status).to eq("pending")
      expect(history.to_status).to eq("placed")
      expect(history.changed_at).to be_present
    end

    it "records the status_message" do
      order = create(:order)
      order.update!(status: "rejected", status_message: "Insufficient margin", status_changed_at: Time.current)

      history = order.status_histories.last
      expect(history.status_message).to eq("Insufficient margin")
    end

    it "tracks multiple status transitions" do
      order = create(:order)
      order.update!(status: "placed", broker_order_id: "12345", placed_at: Time.current, status_changed_at: Time.current)
      order.update!(status: "open", status_changed_at: Time.current)
      order.update!(status: "completed", filled_quantity: order.quantity, status_changed_at: Time.current)

      expect(order.status_histories.count).to eq(3)
      statuses = order.status_histories.order(:changed_at).pluck(:from_status, :to_status)
      expect(statuses).to eq([
        [ "pending", "placed" ],
        [ "placed", "open" ],
        [ "open", "completed" ]
      ])
    end
  end
end
