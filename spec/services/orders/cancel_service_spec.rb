require "rails_helper"

RSpec.describe Orders::CancelService do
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
    create(:order, :open,
           user: user,
           instrument: instrument,
           api_configuration: api_config,
           broker_order_id: "220101000001",
           broker_params: { "variety" => "regular" })
  end

  describe ".call" do
    context "when cancellation succeeds" do
      before do
        stub_request(:delete, "https://api.kite.trade/orders/regular/220101000001")
          .to_return(
            status: 200,
            body: { status: "success", data: { order_id: "220101000001" } }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "updates the order status to cancelled" do
        result = described_class.call(order: order)

        expect(result.status).to eq("cancelled")
        expect(result.status_changed_at).to be_present
      end

      it "returns the cancelled order" do
        result = described_class.call(order: order)
        expect(result).to eq(order.reload)
      end

      context "when user has telegram notifications enabled" do
        let(:strategy) { create(:strategy, :custom, :live, user: user, api_configuration: api_config) }
        let(:order) do
          create(:order, :open,
                 user: user,
                 instrument: instrument,
                 api_configuration: api_config,
                 strategy: strategy,
                 broker_order_id: "220101000001",
                 broker_params: { "variety" => "regular" })
        end

        before { user.update!(telegram_notification_enabled: true, telegram_chat_id: "123") }

        it "creates a notification" do
          expect {
            described_class.call(order: order)
          }.to change(OrderNotification, :count).by(1)

          notification = OrderNotification.last
          expect(notification.message).to include("cancellation")
          expect(notification.recipient).to eq(user)
        end
      end

      context "when user has telegram notifications disabled" do
        before { user.update!(telegram_notification_enabled: false) }

        it "does not create a notification" do
          expect {
            described_class.call(order: order)
          }.not_to change(OrderNotification, :count)
        end
      end
    end

    context "when cancellation fails on broker side" do
      before do
        stub_request(:delete, "https://api.kite.trade/orders/regular/220101000001")
          .to_return(
            status: 400,
            body: { status: "error", message: "Order already executed" }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "raises CancellationError" do
        expect {
          described_class.call(order: order)
        }.to raise_error(Orders::CancelService::CancellationError)
      end
    end

    context "when order is not in cancellable status" do
      let(:order) { create(:order, :completed, api_configuration: api_config) }

      it "raises CancellationError" do
        expect {
          described_class.call(order: order)
        }.to raise_error(Orders::CancelService::CancellationError, /Cannot cancel order/)
      end
    end

    context "when order has no broker_order_id" do
      let(:order) do
        create(:order,
               user: user,
               api_configuration: api_config,
               status: "placed",
               broker_order_id: nil)
      end

      it "raises CancellationError" do
        expect {
          described_class.call(order: order)
        }.to raise_error(Orders::CancelService::CancellationError, /No broker order ID/)
      end
    end

    context "when API configuration is not authorized" do
      let(:api_config) do
        create(:api_configuration,
               user: user,
               oauth_authorized_at: nil,
               access_token: nil)
      end

      it "raises CancellationError" do
        expect {
          described_class.call(order: order)
        }.to raise_error(Orders::CancelService::CancellationError, /not authorized/)
      end
    end

    context "when API token is expired" do
      let(:api_config) do
        create(:api_configuration,
               user: user,
               oauth_authorized_at: 2.days.ago,
               access_token: "expired_token",
               token_expires_at: 1.day.ago)
      end

      it "raises CancellationError" do
        expect {
          described_class.call(order: order)
        }.to raise_error(Orders::CancelService::CancellationError, /token expired/i)
      end
    end
  end
end
