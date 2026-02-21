require "rails_helper"

RSpec.describe Orders::Simulation::FillService do
  let(:user) { create(:user) }
  let(:api_config) do
    create(:api_configuration, :authorized,
           user: user,
           api_key: "test_key",
           api_secret: "test_secret")
  end
  let(:strategy) do
    create(:strategy, :custom, :simulation,
           user: user,
           api_configuration: api_config)
  end
  let(:execution) { Strategies::Execution.create!(strategy: strategy, initiated_at: Time.current) }
  let(:instrument) { create(:instrument, :tradeable) }

  let(:order) do
    create(:order,
           user: user,
           instrument: instrument,
           api_configuration: api_config,
           strategy: strategy,
           strategies_execution: execution,
           status: "pending")
  end

  describe ".call" do
    it "does nothing when orders array is empty" do
      expect { described_class.call(orders: [], api_config: api_config) }.not_to raise_error
    end

    context "with Redis LTP available" do
      before do
        TradeEqt.redis.set("ltp:#{instrument.id}", "150.50")
      end

      after do
        TradeEqt.redis.del("ltp:#{instrument.id}")
      end

      it "marks orders as completed" do
        described_class.call(orders: [ order ], api_config: api_config)

        order.reload
        expect(order.status).to eq("completed")
      end

      it "sets average_price from Redis LTP" do
        described_class.call(orders: [ order ], api_config: api_config)

        order.reload
        expect(order.average_price).to eq(150.50)
      end

      it "sets filled_quantity to order quantity" do
        described_class.call(orders: [ order ], api_config: api_config)

        order.reload
        expect(order.filled_quantity).to eq(order.quantity)
      end

      it "sets status_changed_at" do
        described_class.call(orders: [ order ], api_config: api_config)

        order.reload
        expect(order.status_changed_at).to be_present
      end
    end

    context "with Redis LTP missing, API fallback" do
      before do
        stub_request(:get, /api\.kite\.trade\/quote\/ltp/)
          .to_return(
            status: 200,
            body: {
              status: "success",
              data: { "NSE:#{instrument.symbol}" => { last_price: 200.75 } }
            }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "falls back to API for missing LTPs" do
        described_class.call(orders: [ order ], api_config: api_config)

        order.reload
        expect(order.status).to eq("completed")
        expect(order.average_price).to eq(200.75)
      end
    end

    context "when API fallback also fails" do
      before do
        stub_request(:get, /api\.kite\.trade\/quote\/ltp/)
          .to_return(status: 500, body: "Internal Server Error")
      end

      it "marks orders as completed with nil average_price" do
        described_class.call(orders: [ order ], api_config: api_config)

        order.reload
        expect(order.status).to eq("completed")
        expect(order.average_price).to be_nil
      end
    end
  end
end
