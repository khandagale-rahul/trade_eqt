require "rails_helper"

RSpec.describe Orders::StopLoss::ConvertToMarketService do
  let(:user) { create(:user) }
  let(:api_config) { create(:api_configuration, :authorized, user: user) }
  let(:strategy) do
    create(:strategy, :custom, :live,
           user: user,
           api_configuration: api_config,
           stop_loss_enabled: true,
           stop_loss_percentage: 2.0)
  end
  let(:execution) { create(:strategies_execution, strategy: strategy) }
  let(:instrument) { create(:instrument, :tradeable) }
  let(:entry_order) do
    create(:order, :completed,
           user: user,
           api_configuration: api_config,
           strategy: strategy,
           strategies_execution: execution,
           instrument: instrument,
           transaction_type: "buy",
           filled_quantity: 5,
           average_price: 200.0)
  end

  let(:sl_order) do
    create(:order, :placed,
           user: user,
           api_configuration: api_config,
           strategy: strategy,
           strategies_execution: execution,
           instrument: instrument,
           transaction_type: "sell",
           order_type: "sl_m",
           trigger_price: 196.0,
           stop_loss: true,
           parent_order: entry_order)
  end

  let(:adapter) { instance_double(Orders::Adapters::ZerodhaAdapter) }

  before do
    allow(Orders::Adapters::ZerodhaAdapter).to receive(:new).and_return(adapter)
  end

  describe ".call" do
    context "when order is on exchange (placed)" do
      let(:modify_response) { { success: true, order_id: sl_order.broker_order_id, raw_response: {} } }

      before do
        allow(adapter).to receive(:modify_order).and_return(modify_response)
      end

      it "calls modify_order with order_type and trigger_price only when quantity matches" do
        expect(adapter).to receive(:modify_order).with(sl_order, { order_type: :market, trigger_price: 0 })

        described_class.call(order: sl_order, quantity: sl_order.quantity)
      end

      it "includes quantity in modify_order when it differs from current SL quantity" do
        expect(adapter).to receive(:modify_order).with(sl_order, { order_type: :market, trigger_price: 0, quantity: 10 })

        described_class.call(order: sl_order, quantity: 10)
      end

      it "updates order_type to market in DB" do
        described_class.call(order: sl_order)

        expect(sl_order.reload.order_type).to eq("market")
      end

      it "clears trigger_price in DB" do
        described_class.call(order: sl_order)

        expect(sl_order.reload.trigger_price).to be_nil
      end

      it "updates quantity in DB when it differs from current SL quantity" do
        described_class.call(order: sl_order, quantity: 10)

        expect(sl_order.reload.quantity).to eq(10)
      end

      it "does not update quantity in DB when it matches current SL quantity" do
        original_quantity = sl_order.quantity
        described_class.call(order: sl_order, quantity: original_quantity)

        expect(sl_order.reload.quantity).to eq(original_quantity)
      end

      it "returns the updated order" do
        result = described_class.call(order: sl_order)

        expect(result).to eq(sl_order)
      end

      it "increments modify_count on the order" do
        expect {
          described_class.call(order: sl_order)
        }.to change { sl_order.reload.modify_count }.by(1)
      end
    end

    context "when order is on exchange (trigger_pending)" do
      let(:sl_order) do
        create(:order,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument,
               transaction_type: "sell",
               order_type: "sl_m",
               trigger_price: 196.0,
               stop_loss: true,
               parent_order: entry_order,
               status: "trigger_pending",
               broker_order_id: SecureRandom.alphanumeric(15))
      end
      let(:modify_response) { { success: true, order_id: sl_order.broker_order_id, raw_response: {} } }

      before do
        allow(adapter).to receive(:modify_order).and_return(modify_response)
      end

      it "calls modify_order on the adapter" do
        expect(adapter).to receive(:modify_order)

        described_class.call(order: sl_order)
      end
    end

    context "when order is still pending (not yet on exchange)" do
      let(:sl_order) do
        create(:order,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument,
               transaction_type: "sell",
               order_type: "sl_m",
               trigger_price: 196.0,
               stop_loss: true,
               parent_order: entry_order)
      end

      it "does not call modify_order on the adapter" do
        expect(adapter).not_to receive(:modify_order)

        described_class.call(order: sl_order)
      end

      it "still updates the DB record" do
        described_class.call(order: sl_order)

        sl_order.reload
        expect(sl_order.order_type).to eq("market")
        expect(sl_order.trigger_price).to be_nil
      end

      it "does not increment modify_count (no broker call made)" do
        expect {
          described_class.call(order: sl_order)
        }.not_to change { sl_order.reload.modify_count }
      end
    end

    context "when adapter returns failure" do
      let(:modify_response) { { success: false, message: "Order not modifiable", raw_response: {} } }

      before do
        allow(adapter).to receive(:modify_order).and_return(modify_response)
      end

      it "raises ConversionError" do
        expect {
          described_class.call(order: sl_order)
        }.to raise_error(Orders::StopLoss::ConvertToMarketService::ConversionError)
      end

      it "does not update the DB record" do
        begin
          described_class.call(order: sl_order)
        rescue Orders::StopLoss::ConvertToMarketService::ConversionError
        end

        expect(sl_order.reload.order_type).to eq("sl_m")
      end
    end
  end
end
