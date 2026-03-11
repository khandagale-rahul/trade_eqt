require "rails_helper"

RSpec.describe Orders::ModifyService do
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
           broker_params: { "variety" => "regular" },
           quantity: 10,
           price: 100.00)
  end

  describe ".call" do
    context "when modification succeeds" do
      before do
        stub_request(:put, "https://api.kite.trade/orders/regular/220101000001")
          .to_return(
            status: 200,
            body: { status: "success", data: { order_id: "220101000001" } }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "updates the order with new parameters" do
        result = described_class.call(order: order, params: { quantity: 15, price: 105.00 })

        order.reload
        expect(order.quantity).to eq(15)
        expect(order.price).to eq(105.00)
        expect(order.last_updated_at).to be_present
      end

      it "returns the modified order" do
        result = described_class.call(order: order, params: { quantity: 15 })
        expect(result).to eq(order.reload)
      end

      it "only updates provided parameters" do
        original_quantity = order.quantity
        described_class.call(order: order, params: { price: 110.00 })

        order.reload
        expect(order.quantity).to eq(original_quantity)
        expect(order.price).to eq(110.00)
      end

      it "increments modify_count on the order" do
        expect {
          described_class.call(order: order, params: { price: 105.00 })
        }.to change { order.reload.modify_count }.by(1)
      end
    end

    context "when modification fails on broker side" do
      before do
        stub_request(:put, "https://api.kite.trade/orders/regular/220101000001")
          .to_return(
            status: 400,
            body: { status: "error", message: "Invalid price" }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "raises ModificationError" do
        expect {
          described_class.call(order: order, params: { price: -10 })
        }.to raise_error(Orders::ModifyService::ModificationError)
      end
    end

    context "when order is not in modifiable status" do
      let(:order) { create(:order, :completed, api_configuration: api_config) }

      it "raises ModificationError" do
        expect {
          described_class.call(order: order, params: { quantity: 15 })
        }.to raise_error(Orders::ModifyService::ModificationError, /Cannot modify order/)
      end
    end

    context "when order is pending (not yet placed)" do
      let(:order) { create(:order, api_configuration: api_config, broker_order_id: "123") }

      it "raises ModificationError" do
        expect {
          described_class.call(order: order, params: { quantity: 15 })
        }.to raise_error(Orders::ModifyService::ModificationError, /Cannot modify order/)
      end
    end

    context "when order has no broker_order_id" do
      let(:order) do
        create(:order,
               user: user,
               api_configuration: api_config,
               status: "open",
               broker_order_id: nil)
      end

      it "raises ModificationError" do
        expect {
          described_class.call(order: order, params: { quantity: 15 })
        }.to raise_error(Orders::ModifyService::ModificationError, /No broker order ID/)
      end
    end

    context "when API configuration is not authorized" do
      let(:api_config) do
        create(:api_configuration,
               user: user,
               oauth_authorized_at: nil,
               access_token: nil)
      end

      it "raises ModificationError" do
        expect {
          described_class.call(order: order, params: { quantity: 15 })
        }.to raise_error(Orders::ModifyService::ModificationError, /not authorized/)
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

      it "raises ModificationError" do
        expect {
          described_class.call(order: order, params: { quantity: 15 })
        }.to raise_error(Orders::ModifyService::ModificationError, /token expired/i)
      end
    end

    context "when order is in trigger_pending status" do
      let(:order) do
        create(:order, :limit,
               user: user,
               instrument: instrument,
               api_configuration: api_config,
               broker_order_id: "220101000001",
               broker_params: { "variety" => "regular" },
               status: "trigger_pending")
      end

      before do
        stub_request(:put, "https://api.kite.trade/orders/regular/220101000001")
          .to_return(
            status: 200,
            body: { status: "success", data: { order_id: "220101000001" } }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "allows modification" do
        result = described_class.call(order: order, params: { trigger_price: 98.00 })

        order.reload
        expect(order.trigger_price).to eq(98.00)
      end
    end
  end
end
