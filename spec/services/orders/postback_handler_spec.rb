require "rails_helper"

RSpec.describe Orders::PostbackHandler do
  let(:user) { create(:user) }
  let(:api_config) do
    create(:api_configuration,
           user: user,
           oauth_authorized_at: Time.current,
           access_token: "test_token",
           token_expires_at: 1.day.from_now)
  end
  let(:order) do
    create(:order, :placed,
           user: user,
           api_configuration: api_config,
           broker_order_id: "220101000001")
  end

  describe ".call" do
    let(:postback_params) do
      {
        order_id: "220101000001",
        exchange_order_id: "1100000001234",
        status: "complete",
        status_message: nil,
        filled_quantity: "10",
        pending_quantity: "0",
        cancelled_quantity: "0",
        average_price: "100.25",
        exchange_timestamp: "2026-02-03 10:30:00"
      }
    end

    context "when order is found" do
      before { order }

      it "updates the order status" do
        result = described_class.call(api_config: api_config, params: postback_params)

        expect(result.status).to eq("completed")
        expect(result.filled_quantity).to eq(10)
        expect(result.average_price).to eq(100.25)
        expect(result.exchange_order_id).to eq("1100000001234")
      end

      it "records status history" do
        expect {
          described_class.call(api_config: api_config, params: postback_params)
        }.to change { order.status_histories.count }.by(1)

        history = order.status_histories.last
        expect(history.from_status).to eq("placed")
        expect(history.to_status).to eq("completed")
      end

      context "when status changes to rejected" do
        let(:postback_params) do
          {
            order_id: "220101000001",
            status: "rejected",
            status_message: "Insufficient funds",
            filled_quantity: "0",
            pending_quantity: "0",
            cancelled_quantity: "0"
          }
        end

        it "updates the order with rejection message" do
          result = described_class.call(api_config: api_config, params: postback_params)

          expect(result.status).to eq("rejected")
          expect(result.status_message).to eq("Insufficient funds")
        end
      end

      context "when status changes to cancelled" do
        let(:postback_params) do
          {
            order_id: "220101000001",
            status: "cancelled",
            filled_quantity: "5",
            pending_quantity: "0",
            cancelled_quantity: "5"
          }
        end

        it "updates the order with partial fill info" do
          result = described_class.call(api_config: api_config, params: postback_params)

          expect(result.status).to eq("cancelled")
          expect(result.filled_quantity).to eq(5)
          expect(result.cancelled_quantity).to eq(5)
        end
      end

      context "when status is the same" do
        let(:order) { create(:order, :open, api_configuration: api_config, broker_order_id: "220101000001") }
        let(:postback_params) do
          {
            order_id: "220101000001",
            status: "open",
            filled_quantity: "0",
            pending_quantity: "10"
          }
        end

        it "does not create duplicate status history" do
          expect {
            described_class.call(api_config: api_config, params: postback_params)
          }.not_to change { order.status_histories.count }
        end
      end
    end

    context "when order is not found" do
      let(:postback_params) do
        {
          order_id: "nonexistent_order",
          status: "COMPLETE"
        }
      end

      it "returns nil and logs warning" do
        expect(Rails.logger).to receive(:warn).with(hash_including(message: "Unknown order"))

        result = described_class.call(api_config: api_config, params: postback_params)

        expect(result).to be_nil
      end
    end
  end
end
