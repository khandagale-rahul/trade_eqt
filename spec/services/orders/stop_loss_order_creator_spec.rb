require "rails_helper"

RSpec.describe Orders::StopLossOrderCreator do
  let(:user) { create(:user) }
  let(:api_config) { create(:api_configuration, :authorized, user: user) }
  let(:strategy) do
    create(:strategy, :custom, :live,
           user: user,
           api_configuration: api_config,
           position_type: :long,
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
           quantity: 5,
           filled_quantity: 5,
           average_price: 200.0)
  end

  describe ".call" do
    subject(:result) { described_class.call(entry_order: entry_order) }

    before { entry_order } # ensure entry_order exists before counting

    it "creates an SL-M exit order" do
      expect { result }.to change(Order, :count).by(1)
    end

    it "returns the new order" do
      expect(result).to be_a(Order)
      expect(result).to be_persisted
    end

    it "sets order_type from strategy exit_order_type (sl_m by default)" do
      expect(result.order_type).to eq("sl_m")
    end

    it "sets stop_loss to true" do
      expect(result.stop_loss).to be true
    end

    it "sets transaction_type to exit direction" do
      expect(result.transaction_type).to eq("sell")
    end

    it "sets parent_order to entry_order" do
      expect(result.parent_order).to eq(entry_order)
    end

    it "uses filled_quantity not strategy quantity" do
      expect(result.quantity).to eq(entry_order.filled_quantity)
    end

    it "does not assign a tag (PlaceService handles tags)" do
      expect(result.tag).to be_nil
    end

    context "trigger price for long strategy" do
      it "calculates trigger_price as average_price * (1 - sl_pct / 100)" do
        # 200.0 * (1 - 2.0/100) = 200.0 * 0.98 = 196.0
        expect(result.trigger_price).to eq(196.0)
      end
    end

    context "trigger price for short strategy" do
      let(:strategy) do
        create(:strategy, :custom, :live,
               user: user,
               api_configuration: api_config,
               position_type: :short,
               stop_loss_enabled: true,
               stop_loss_percentage: 2.0)
      end
      let(:entry_order) do
        create(:order, :completed,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument,
               transaction_type: "sell",
               quantity: 5,
               filled_quantity: 5,
               average_price: 200.0)
      end

      it "calculates trigger_price as average_price * (1 + sl_pct / 100)" do
        # 200.0 * (1 + 2.0/100) = 200.0 * 1.02 = 204.0
        expect(result.transaction_type).to eq("buy")
        expect(result.trigger_price).to eq(204.0)
      end
    end

    context "rounding — no tick_size (falls back to 2dp)" do
      let(:entry_order) do
        create(:order, :completed,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument,
               transaction_type: "buy",
               quantity: 3,
               filled_quantity: 3,
               average_price: 150.33)
      end

      it "rounds trigger_price to 2 decimal places when no tick_size" do
        # instrument factory has no tick_size, so tick_size is nil
        # 150.33 * 0.98 = 147.3234 → 147.32
        expect(result.trigger_price).to eq(147.32)
      end
    end

    context "tick-size aware rounding" do
      let(:instrument_with_tick) do
        create(:instrument, :tradeable, tick_size: 0.05)
      end
      let(:entry_order) do
        create(:order, :completed,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument_with_tick,
               transaction_type: "buy",
               quantity: 10,
               filled_quantity: 10,
               average_price: 196.03)
      end

      it "floors trigger_price to nearest tick for long strategy" do
        # raw = 196.03 * 0.98 = 192.1094 → floor to 0.05 tick → 192.10
        expect(result.trigger_price).to eq(192.10)
      end

      context "short strategy" do
        let(:strategy) do
          create(:strategy, :custom, :live,
                 user: user,
                 api_configuration: api_config,
                 position_type: :short,
                 stop_loss_enabled: true,
                 stop_loss_percentage: 2.0)
        end
        let(:entry_order) do
          create(:order, :completed,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument_with_tick,
                 transaction_type: "sell",
                 quantity: 10,
                 filled_quantity: 10,
                 average_price: 196.03)
        end

        it "ceils trigger_price to nearest tick for short strategy" do
          # raw = 196.03 * 1.02 = 199.9506 → ceil to 0.05 tick → 200.00
          expect(result.trigger_price).to eq(200.00)
        end
      end
    end

    context "when exit_order_type is sl" do
      let(:strategy) do
        create(:strategy, :custom, :live,
               user: user,
               api_configuration: api_config,
               position_type: :long,
               exit_order_type: :sl,
               stop_loss_enabled: true,
               stop_loss_percentage: 2.0)
      end

      it "sets order_type to sl" do
        expect(result.order_type).to eq("sl")
      end

      it "sets trigger_price correctly" do
        # 200.0 * (1 - 2.0/100) = 196.0
        expect(result.trigger_price).to eq(196.0)
      end

      it "sets price with 0.5% buffer below trigger for long (SELL SL)" do
        # trigger = 196.0; price = 196.0 * 0.995 = 195.02
        expect(result.price).to eq(195.02)
      end

      context "short strategy with sl exit" do
        let(:strategy) do
          create(:strategy, :custom, :live,
                 user: user,
                 api_configuration: api_config,
                 position_type: :short,
                 exit_order_type: :sl,
                 stop_loss_enabled: true,
                 stop_loss_percentage: 2.0)
        end
        let(:entry_order) do
          create(:order, :completed,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument,
                 transaction_type: "sell",
                 quantity: 5,
                 filled_quantity: 5,
                 average_price: 200.0)
        end

        it "sets price with 0.5% buffer above trigger for short (BUY SL)" do
          # trigger = 200.0 * 1.02 = 204.0; price = 204.0 * 1.005 = 205.02
          expect(result.price).to eq(205.02)
        end
      end
    end

    context "when exit_order_type is market" do
      let(:strategy) do
        create(:strategy, :custom, :live,
               user: user,
               api_configuration: api_config,
               position_type: :long,
               exit_order_type: :market,
               stop_loss_enabled: true,
               stop_loss_percentage: 2.0)
      end

      it "sets order_type to market" do
        expect(result.order_type).to eq("market")
      end

      it "does not set trigger_price" do
        expect(result.trigger_price).to be_nil
      end

      it "does not set price" do
        expect(result.price).to be_nil
      end
    end

    context "when exit_order_type is limit" do
      let(:strategy) do
        create(:strategy, :custom, :live,
               user: user,
               api_configuration: api_config,
               position_type: :long,
               exit_order_type: :limit,
               stop_loss_enabled: true,
               stop_loss_percentage: 2.0)
      end

      it "sets order_type to limit" do
        expect(result.order_type).to eq("limit")
      end

      it "sets price to sl_level for long (avg * (1 - sl%))" do
        # 200.0 * (1 - 2/100) = 196.0
        expect(result.price).to eq(196.0)
      end

      it "does not set trigger_price" do
        expect(result.trigger_price).to be_nil
      end

      context "short strategy" do
        let(:strategy) do
          create(:strategy, :custom, :live,
                 user: user,
                 api_configuration: api_config,
                 position_type: :short,
                 exit_order_type: :limit,
                 stop_loss_enabled: true,
                 stop_loss_percentage: 2.0)
        end
        let(:entry_order) do
          create(:order, :completed,
                 user: user,
                 api_configuration: api_config,
                 strategy: strategy,
                 strategies_execution: execution,
                 instrument: instrument,
                 transaction_type: "sell",
                 quantity: 5,
                 filled_quantity: 5,
                 average_price: 200.0)
        end

        it "sets price to sl_level for short (avg * (1 + sl%))" do
          # 200.0 * (1 + 2/100) = 204.0
          expect(result.price).to eq(204.0)
        end
      end
    end

    context "idempotency" do
      it "returns nil when called a second time" do
        described_class.call(entry_order: entry_order)

        expect(described_class.call(entry_order: entry_order)).to be_nil
      end

      it "does not create duplicate orders" do
        described_class.call(entry_order: entry_order)

        expect {
          described_class.call(entry_order: entry_order)
        }.not_to change(Order, :count)
      end
    end
  end
end
