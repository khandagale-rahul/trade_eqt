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

    context "tag assignment" do
      before do
        stub_request(:post, "https://api.kite.trade/orders/regular")
          .to_return(
            status: 200,
            body: { status: "success", data: { order_id: "220101000001" } }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "sets the tag to order.id before the API call" do
        described_class.call(order: order)

        order.reload
        expect(order.tag).to eq(order.id.to_s)
      end

      it "persists the tag to the database" do
        described_class.call(order: order)

        expect(Order.find(order.id).tag).to eq(order.id.to_s)
      end

      it "sends the tag in the broker payload" do
        described_class.call(order: order)

        expect(WebMock).to have_requested(:post, "https://api.kite.trade/orders/regular")
          .with { |req| req.body.include?("tag=#{order.id}") }
      end
    end

    context "when placement fails but order found at broker (reconciliation)" do
      let(:broker_order_id) { "220101000099" }

      before do
        stub_request(:post, "https://api.kite.trade/orders/regular")
          .to_return(
            status: 200,
            body: { status: "failed", message: "Request timed out" }.to_json,
            headers: { "Content-Type" => "application/json" }
          )

        stub_request(:get, "https://api.kite.trade/orders")
          .to_return(
            status: 200,
            body: {
              status: "success",
              data: [
                { "order_id" => broker_order_id, "tag" => order.id.to_s, "status" => "OPEN", "tradingsymbol" => "RELIANCE" }
              ]
            }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "reconciles the order from broker" do
        result = described_class.call(order: order)

        order.reload
        expect(order.status).to eq("placed")
        expect(order.broker_order_id).to eq(broker_order_id)
      end

      it "returns the reconciled order" do
        result = described_class.call(order: order)
        expect(result).to eq(order.reload)
      end
    end

    context "when placement fails, not at broker, retry succeeds" do
      before do
        stub_request(:post, "https://api.kite.trade/orders/regular")
          .to_return(
            { status: 200, body: { status: "failed", message: "Request timed out" }.to_json, headers: { "Content-Type" => "application/json" } },
            { status: 200, body: { status: "success", data: { order_id: "220101000002" } }.to_json, headers: { "Content-Type" => "application/json" } }
          )

        stub_request(:get, "https://api.kite.trade/orders")
          .to_return(
            status: 200,
            body: { status: "success", data: [] }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "places the order on retry" do
        result = described_class.call(order: order)

        order.reload
        expect(order.status).to eq("placed")
        expect(order.broker_order_id).to eq("220101000002")
      end
    end

    context "when placement fails, not at broker, retry fails, still not at broker" do
      before do
        stub_request(:post, "https://api.kite.trade/orders/regular")
          .to_return(
            status: 200,
            body: { status: "failed", message: "Insufficient margin" }.to_json,
            headers: { "Content-Type" => "application/json" }
          )

        stub_request(:get, "https://api.kite.trade/orders")
          .to_return(
            status: 200,
            body: { status: "success", data: [] }.to_json,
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

    context "when reconciliation itself errors" do
      before do
        stub_request(:post, "https://api.kite.trade/orders/regular")
          .to_return(
            status: 200,
            body: { status: "failed", message: "Connection reset" }.to_json,
            headers: { "Content-Type" => "application/json" }
          )

        stub_request(:get, "https://api.kite.trade/orders")
          .to_return(status: 500, body: "Internal Server Error")
      end

      it "falls back to rejection" do
        expect {
          described_class.call(order: order)
        }.to raise_error(Orders::PlaceService::PlacementError)

        order.reload
        expect(order.status).to eq("rejected")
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

        stub_request(:get, "https://api.kite.trade/orders")
          .to_return(
            status: 200,
            body: { status: "success", data: [] }.to_json,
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
