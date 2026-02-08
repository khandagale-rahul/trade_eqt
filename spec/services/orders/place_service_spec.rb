require "rails_helper"

RSpec.describe Orders::PlaceService do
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
    create(:order,
           user: user,
           instrument: instrument,
           api_configuration: api_config,
           transaction_type: "buy",
           order_type: "market",
           product_type: "intraday",
           quantity: 10,
           exchange: "nse")
  end

  describe ".call" do
    context "when order placement succeeds" do
      before do
        stub_request(:post, "https://api.kite.trade/orders/regular")
          .to_return(
            status: 200,
            body: { status: "success", data: { order_id: "220101000001" } }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "updates the order with broker_order_id" do
        result = described_class.call(order: order)

        expect(result.broker_order_id).to eq("220101000001")
        expect(result.status).to eq("placed")
        expect(result.placed_at).to be_present
      end

      it "returns the order" do
        result = described_class.call(order: order)
        expect(result).to eq(order.reload)
      end
    end

    context "when order placement fails" do
      before do
        stub_request(:post, "https://api.kite.trade/orders/regular")
          .to_return(
            status: 200,
            body: { status: "failed", message: "Insufficient margin" }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "marks the order as rejected" do
        expect {
          described_class.call(order: order)
        }.to raise_error(Orders::PlaceService::PlacementError)

        order.reload
        expect(order.status).to eq("rejected")
        expect(order.status_message).to include("Insufficient margin")
      end
    end

    context "when order is already placed" do
      let(:order) { create(:order, :placed, api_configuration: api_config) }

      it "raises PlacementError" do
        expect {
          described_class.call(order: order)
        }.to raise_error(Orders::PlaceService::PlacementError, /already placed/)
      end
    end

    context "when API configuration is not authorized" do
      let(:api_config) do
        create(:api_configuration,
               user: user,
               oauth_authorized_at: nil,
               access_token: nil)
      end

      it "raises PlacementError" do
        expect {
          described_class.call(order: order)
        }.to raise_error(Orders::PlaceService::PlacementError, /not authorized/)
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

      it "raises PlacementError" do
        expect {
          described_class.call(order: order)
        }.to raise_error(Orders::PlaceService::PlacementError, /token expired/i)
      end
    end
  end
end
