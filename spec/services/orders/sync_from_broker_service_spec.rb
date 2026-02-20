require "rails_helper"

RSpec.describe Orders::SyncFromBrokerService do
  let(:user) { create(:user) }
  let(:api_config) do
    create(:api_configuration,
           user: user,
           api_key: "test_api_key",
           api_secret: "test_api_secret",
           access_token: "test_access_token",
           oauth_authorized_at: Time.current,
           token_expires_at: 1.day.from_now)
  end
  let(:instrument) { create(:instrument, :tradeable, symbol: "RELIANCE") }
  let(:order) do
    create(:order, :placed,
           user: user,
           instrument: instrument,
           api_configuration: api_config,
           broker_order_id: "220101000001",
           quantity: 10,
           filled_quantity: 0)
  end

  let(:broker_order_detail_url) { "https://api.kite.trade/orders/220101000001" }

  describe ".call" do
    context "when order has no broker_order_id" do
      let(:order) do
        create(:order,
               user: user,
               instrument: instrument,
               api_configuration: api_config,
               broker_order_id: nil)
      end

      it "skips sync" do
        result = described_class.call(order: order)

        expect(result[:status]).to eq("skipped")
        expect(result[:reason]).to eq("no_broker_order_id")
      end
    end

    context "when broker API fails" do
      before do
        stub_request(:get, broker_order_detail_url)
          .to_return(
            status: 200,
            body: { status: "error", message: "Invalid order id" }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "returns failed status" do
        result = described_class.call(order: order)

        expect(result[:status]).to eq("failed")
        expect(result[:message]).to eq("Invalid order id")
      end
    end

    context "when broker API returns empty data" do
      before do
        stub_request(:get, broker_order_detail_url)
          .to_return(
            status: 200,
            body: { status: "success", data: [] }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "returns failed status" do
        result = described_class.call(order: order)

        expect(result[:status]).to eq("failed")
        expect(result[:message]).to eq("No order data returned")
      end
    end

    context "when order status and filled_quantity are unchanged" do
      before do
        stub_request(:get, broker_order_detail_url)
          .to_return(
            status: 200,
            body: {
              status: "success",
              data: [
                {
                  "status" => "OPEN PENDING",
                  "filled_quantity" => 0,
                  "pending_quantity" => 10,
                  "cancelled_quantity" => 0
                }
              ]
            }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "skips update" do
        result = described_class.call(order: order)

        expect(result[:status]).to eq("skipped")
      end

      it "does not update the order" do
        expect { described_class.call(order: order) }
          .not_to change { order.reload.updated_at }
      end
    end

    context "when order status has changed to COMPLETE" do
      before do
        stub_request(:get, broker_order_detail_url)
          .to_return(
            status: 200,
            body: {
              status: "success",
              data: [
                { "status" => "OPEN PENDING", "filled_quantity" => 0, "pending_quantity" => 10, "cancelled_quantity" => 0 },
                {
                  "status" => "COMPLETE",
                  "exchange_order_id" => "1100000001234",
                  "status_message" => nil,
                  "filled_quantity" => 10,
                  "pending_quantity" => 0,
                  "cancelled_quantity" => 0,
                  "average_price" => 100.25,
                  "exchange_timestamp" => "2026-02-18 10:30:00"
                }
              ]
            }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "returns success" do
        result = described_class.call(order: order)

        expect(result[:status]).to eq("success")
      end

      it "updates the order status to completed" do
        described_class.call(order: order)

        order.reload
        expect(order.status).to eq("completed")
        expect(order.filled_quantity).to eq(10)
        expect(order.average_price).to eq(100.25)
        expect(order.exchange_order_id).to eq("1100000001234")
      end

      it "uses the last element of the data array" do
        described_class.call(order: order)

        expect(order.reload.status).to eq("completed")
      end

      it "records status history" do
        expect {
          described_class.call(order: order)
        }.to change { order.status_histories.count }.by(1)

        history = order.status_histories.last
        expect(history.from_status).to eq("placed")
        expect(history.to_status).to eq("completed")
      end

      it "stores raw API data in broker_response[:last_sync]" do
        described_class.call(order: order)

        expect(order.reload.broker_response["last_sync"]).to be_present
        expect(order.reload.broker_response["last_sync"]["status"]).to eq("COMPLETE")
      end

      it "enqueues SyncTradesJob" do
        expect(Orders::SyncTradesJob).to receive(:perform_async).with(order.id)

        described_class.call(order: order)
      end
    end

    context "when filled_quantity increases but status is unchanged" do
      let(:order) do
        create(:order, :open,
               user: user,
               instrument: instrument,
               api_configuration: api_config,
               broker_order_id: "220101000001",
               quantity: 10,
               filled_quantity: 5)
      end

      before do
        stub_request(:get, broker_order_detail_url)
          .to_return(
            status: 200,
            body: {
              status: "success",
              data: [
                {
                  "status" => "OPEN",
                  "filled_quantity" => 8,
                  "pending_quantity" => 2,
                  "cancelled_quantity" => 0,
                  "average_price" => 100.0
                }
              ]
            }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "enqueues SyncTradesJob" do
        expect(Orders::SyncTradesJob).to receive(:perform_async).with(order.id)

        described_class.call(order: order)
      end

      it "does not record status history" do
        expect {
          described_class.call(order: order)
        }.not_to change { order.status_histories.count }
      end
    end

    context "when status changes to rejected" do
      before do
        stub_request(:get, broker_order_detail_url)
          .to_return(
            status: 200,
            body: {
              status: "success",
              data: [
                {
                  "status" => "REJECTED",
                  "status_message" => "Insufficient funds",
                  "filled_quantity" => 0,
                  "pending_quantity" => 0,
                  "cancelled_quantity" => 0
                }
              ]
            }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "updates the order with rejection message" do
        described_class.call(order: order)

        order.reload
        expect(order.status).to eq("rejected")
        expect(order.status_message).to eq("Insufficient funds")
      end

      it "does not enqueue SyncTradesJob" do
        expect(Orders::SyncTradesJob).not_to receive(:perform_async)

        described_class.call(order: order)
      end
    end

    context "when notification is enabled and status changes" do
      let(:strategy) { create(:strategy, :custom, :live, user: user, api_configuration: api_config) }
      let(:order) do
        create(:order, :placed,
               user: user,
               instrument: instrument,
               api_configuration: api_config,
               strategy: strategy,
               broker_order_id: "220101000001",
               quantity: 10,
               filled_quantity: 0)
      end

      before do
        user.update!(telegram_notification_enabled: true, telegram_chat_id: "123456789")

        stub_request(:get, broker_order_detail_url)
          .to_return(
            status: 200,
            body: {
              status: "success",
              data: [
                {
                  "status" => "COMPLETE",
                  "filled_quantity" => 10,
                  "pending_quantity" => 0,
                  "cancelled_quantity" => 0,
                  "average_price" => 100.25
                }
              ]
            }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "creates an order notification" do
        expect {
          described_class.call(order: order)
        }.to change { order.order_notifications.count }.by(1)
      end
    end

    context "when notification is disabled" do
      before do
        user.update!(telegram_notification_enabled: false)

        stub_request(:get, broker_order_detail_url)
          .to_return(
            status: 200,
            body: {
              status: "success",
              data: [
                {
                  "status" => "COMPLETE",
                  "filled_quantity" => 10,
                  "pending_quantity" => 0,
                  "cancelled_quantity" => 0,
                  "average_price" => 100.25
                }
              ]
            }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "does not create an order notification" do
        expect {
          described_class.call(order: order)
        }.not_to change { order.order_notifications.count }
      end
    end

    context "when an unexpected error occurs" do
      before do
        allow_any_instance_of(Zerodha::ApiService).to receive(:get_order_detail).and_raise(StandardError, "connection timeout")
      end

      it "returns failed status with error message" do
        result = described_class.call(order: order)

        expect(result[:status]).to eq("failed")
        expect(result[:message]).to eq("connection timeout")
      end
    end
  end
end
