require "rails_helper"

RSpec.describe Orders::Adapters::ZerodhaAdapter do
  let(:api_config) do
    create(:api_configuration,
           api_key: "test_api_key",
           api_secret: "test_api_secret",
           access_token: "test_access_token",
           oauth_authorized_at: Time.current,
           token_expires_at: 1.day.from_now)
  end
  let(:adapter) { described_class.new(api_config) }

  describe "#build_payload" do
    let(:instrument) { create(:instrument, :tradeable, symbol: "RELIANCE") }
    let(:order) do
      build(:order,
            instrument: instrument,
            api_configuration: api_config,
            transaction_type: "buy",
            order_type: "market",
            product_type: "intraday",
            quantity: 10,
            exchange: "nse",
            tag: "TEST123")
    end

    it "builds the correct payload" do
      payload = adapter.build_payload(order)

      expect(payload[:variety]).to eq("regular")
      expect(payload[:tradingsymbol]).to eq("RELIANCE")
      expect(payload[:exchange]).to eq("NSE")
      expect(payload[:transaction_type]).to eq("BUY")
      expect(payload[:order_type]).to eq("MARKET")
      expect(payload[:quantity]).to eq(10)
      expect(payload[:product]).to eq("MIS")
      expect(payload[:tag]).to eq("TEST123")
    end

    it "maps INTRADAY to MIS" do
      order.product_type = :intraday
      payload = adapter.build_payload(order)
      expect(payload[:product]).to eq("MIS")
    end

    it "includes price for LIMIT orders" do
      order.order_type = :limit
      order.price = 100.50
      payload = adapter.build_payload(order)
      expect(payload[:price]).to eq(100.50)
    end

    it "excludes nil values" do
      payload = adapter.build_payload(order)
      expect(payload).not_to have_key(:price)
      expect(payload).not_to have_key(:trigger_price)
    end
  end

  describe "#place_order" do
    let(:instrument) { create(:instrument, :tradeable, symbol: "RELIANCE") }
    let(:order) do
      create(:order,
             instrument: instrument,
             api_configuration: api_config,
             transaction_type: "buy",
             order_type: "market",
             product_type: "intraday",
             quantity: 10,
             exchange: "nse")
    end

    context "when API returns success" do
      before do
        stub_request(:post, "https://api.kite.trade/orders/regular")
          .to_return(
            status: 200,
            body: { status: "success", data: { order_id: "220101000001" } }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "returns success with order_id" do
        result = adapter.place_order(order)

        expect(result[:success]).to be true
        expect(result[:order_id]).to eq("220101000001")
        expect(result[:raw_response]).to be_present
      end
    end

    context "when API returns error" do
      before do
        stub_request(:post, "https://api.kite.trade/orders/regular")
          .to_return(
            status: 400,
            body: { status: "error", message: "Insufficient margin" }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "returns failure with message" do
        result = adapter.place_order(order)

        expect(result[:success]).to be false
        expect(result[:message]).to include("Insufficient margin")
      end
    end
  end

  describe "#modify_order" do
    let(:order) do
      create(:order, :open,
             api_configuration: api_config,
             broker_order_id: "220101000001",
             broker_params: { "variety" => "regular" },
             order_type: "limit",
             price: 100.0,
             validity: "day")
    end

    context "when building modify payload" do
      before do
        stub_request(:put, "https://api.kite.trade/orders/regular/220101000001")
          .to_return(
            status: 200,
            body: { status: "success", data: { order_id: "220101000001" } }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "uses enum string values (not raw integers) for order_type and validity" do
        result = adapter.modify_order(order, { price: 105.0 })

        expect(result[:success]).to be true
        expect(WebMock).to have_requested(:put, "https://api.kite.trade/orders/regular/220101000001")
          .with { |req| req.body.include?("order_type=LIMIT") && req.body.include?("validity=DAY") }
      end
    end
  end

  describe "#find_order_by_tag" do
    let(:tag) { "12345" }

    context "when matching order found" do
      before do
        stub_request(:get, "https://api.kite.trade/orders")
          .to_return(
            status: 200,
            body: {
              status: "success",
              data: [
                { "order_id" => "AAA111", "tag" => "99999", "status" => "OPEN" },
                { "order_id" => "BBB222", "tag" => tag, "status" => "COMPLETE" }
              ]
            }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "returns the matching order data" do
        result = adapter.find_order_by_tag(tag)

        expect(result[:order_id]).to eq("BBB222")
        expect(result[:status]).to eq("COMPLETE")
        expect(result[:raw_response]).to include("order_id" => "BBB222")
      end
    end

    context "when no matching order found" do
      before do
        stub_request(:get, "https://api.kite.trade/orders")
          .to_return(
            status: 200,
            body: {
              status: "success",
              data: [
                { "order_id" => "AAA111", "tag" => "other", "status" => "OPEN" }
              ]
            }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "returns nil" do
        expect(adapter.find_order_by_tag(tag)).to be_nil
      end
    end

    context "when order list is empty" do
      before do
        stub_request(:get, "https://api.kite.trade/orders")
          .to_return(
            status: 200,
            body: { status: "success", data: [] }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "returns nil" do
        expect(adapter.find_order_by_tag(tag)).to be_nil
      end
    end

    context "when broker API fails" do
      before do
        stub_request(:get, "https://api.kite.trade/orders")
          .to_return(status: 500, body: "Internal Server Error")
      end

      it "returns nil" do
        expect(adapter.find_order_by_tag(tag)).to be_nil
      end
    end
  end

  describe "#cancel_order" do
    let(:order) do
      create(:order, :open,
             api_configuration: api_config,
             broker_order_id: "220101000001",
             broker_params: { "variety" => "regular" })
    end

    context "when API returns success" do
      before do
        stub_request(:delete, "https://api.kite.trade/orders/regular/220101000001")
          .to_return(
            status: 200,
            body: { status: "success", data: { order_id: "220101000001" } }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "returns success" do
        result = adapter.cancel_order(order)

        expect(result[:success]).to be true
        expect(result[:order_id]).to eq("220101000001")
      end
    end
  end
end
