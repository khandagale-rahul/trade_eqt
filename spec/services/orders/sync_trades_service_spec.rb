require "rails_helper"

RSpec.describe Orders::SyncTradesService do
  let(:user) { create(:user) }
  let(:api_config) { create(:api_configuration, :zerodha, :authorized, user: user) }
  let(:instrument) { create(:instrument) }
  let(:order) do
    create(:order, :placed,
      user: user,
      api_configuration: api_config,
      instrument: instrument,
      broker_order_id: "220303000123456",
      filled_quantity: 10
    )
  end

  describe ".call" do
    context "when order has no fills" do
      let(:order) do
        create(:order, :placed,
          user: user,
          api_configuration: api_config,
          instrument: instrument,
          broker_order_id: "220303000123456",
          filled_quantity: 0
        )
      end

      it "skips sync" do
        result = described_class.call(order: order)

        expect(result[:status]).to eq("skipped")
        expect(result[:reason]).to eq("no_fills")
      end
    end

    context "when order has no broker_order_id" do
      let(:order) do
        create(:order,
          user: user,
          api_configuration: api_config,
          instrument: instrument,
          broker_order_id: nil,
          filled_quantity: 10
        )
      end

      it "skips sync" do
        result = described_class.call(order: order)

        expect(result[:status]).to eq("skipped")
        expect(result[:reason]).to eq("no_broker_order_id")
      end
    end

    context "when broker API returns trades" do
      let(:trades_response) do
        {
          success: true,
          trades: [
            {
              reference_number: "50000000001",
              exchange_reference_number: "321654987",
              quantity: 5,
              price: 150.50,
              transaction_type: "BUY",
              traded_at: "2024-03-03 10:15:03",
              broker_data: { "reference_number" => "50000000001" }
            },
            {
              reference_number: "50000000002",
              exchange_reference_number: "321654988",
              quantity: 5,
              price: 150.60,
              transaction_type: "BUY",
              traded_at: "2024-03-03 10:15:07",
              broker_data: { "reference_number" => "50000000002" }
            }
          ],
          raw_response: {}
        }
      end

      before do
        adapter = instance_double(Orders::Adapters::ZerodhaAdapter)
        allow(Orders::Adapters::ZerodhaAdapter).to receive(:new).and_return(adapter)
        allow(adapter).to receive(:fetch_trades).and_return(trades_response)
      end

      it "creates trade records" do
        expect { described_class.call(order: order) }
          .to change(Trade, :count).by(2)
      end

      it "returns success with count" do
        result = described_class.call(order: order)

        expect(result[:status]).to eq("success")
        expect(result[:trades_synced]).to eq(2)
      end

      it "sets correct attributes on trades" do
        described_class.call(order: order)

        trade = Trade.find_by(reference_number: "50000000001")
        expect(trade.order).to eq(order)
        expect(trade.quantity).to eq(5)
        expect(trade.price).to eq(150.50)
        expect(trade).to be_transaction_type_buy
      end

      it "does not duplicate existing trades" do
        described_class.call(order: order)

        expect { described_class.call(order: order) }
          .not_to change(Trade, :count)
      end
    end

    context "when broker API fails" do
      before do
        adapter = instance_double(Orders::Adapters::ZerodhaAdapter)
        allow(Orders::Adapters::ZerodhaAdapter).to receive(:new).and_return(adapter)
        allow(adapter).to receive(:fetch_trades).and_return({
          success: false,
          message: "Unable to fetch order trades"
        })
      end

      it "returns failure status" do
        result = described_class.call(order: order)

        expect(result[:status]).to eq("failed")
        expect(result[:message]).to eq("Unable to fetch order trades")
      end
    end

    context "when broker returns empty trades" do
      before do
        adapter = instance_double(Orders::Adapters::ZerodhaAdapter)
        allow(Orders::Adapters::ZerodhaAdapter).to receive(:new).and_return(adapter)
        allow(adapter).to receive(:fetch_trades).and_return({
          success: true,
          trades: [],
          raw_response: {}
        })
      end

      it "skips with no_trades_data reason" do
        result = described_class.call(order: order)

        expect(result[:status]).to eq("skipped")
        expect(result[:reason]).to eq("no_trades_data")
      end
    end
  end
end
