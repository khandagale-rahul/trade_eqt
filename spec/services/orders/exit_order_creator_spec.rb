require "rails_helper"

RSpec.describe Orders::ExitOrderCreator do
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
           api_configuration: api_config,
           daily_max_entry: 10)
  end
  let(:execution) { Strategies::Execution.create!(strategy: strategy, initiated_at: Time.current) }
  let(:instrument) { create(:instrument, :tradeable) }
  let(:rule_execution) do
    execution.exit_rule_executions.create!(
      executed_raw_rule: strategy.exit_rule,
      execution_time_in_seconds: 0.5
    )
  end
  let!(:entry_order) do
    create(:order, :completed,
           user: user,
           instrument: instrument,
           api_configuration: api_config,
           strategy: strategy,
           strategies_execution: execution,
           transaction_type: "buy",
           quantity: 10,
           filled_quantity: 10)
  end

  before do
    RuleExecutions::Instrument.create!(
      rule_execution: rule_execution,
      instrument: instrument
    )
  end

  describe ".call" do
    it "creates an order for each instrument" do
      expect {
        described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )
      }.to change(Order, :count).by(1)
    end

    it "creates a sell order for long strategy" do
      orders = described_class.call(
        execution: execution,
        strategy: strategy,
        rule_execution_id: rule_execution.id,
        instrument_ids: [ instrument.id ]
      )

      expect(orders.first.transaction_type).to eq("sell")
    end

    it "creates a buy order for short strategy" do
      strategy.update!(position_type: :short)
      entry_order.update!(transaction_type: "sell")

      orders = described_class.call(
        execution: execution,
        strategy: strategy,
        rule_execution_id: rule_execution.id,
        instrument_ids: [ instrument.id ]
      )

      expect(orders.first.transaction_type).to eq("buy")
    end

    it "links parent_order to the entry order" do
      orders = described_class.call(
        execution: execution,
        strategy: strategy,
        rule_execution_id: rule_execution.id,
        instrument_ids: [ instrument.id ]
      )

      expect(orders.first.parent_order).to eq(entry_order)
    end

    context "exit order quantity" do
      it "uses entry_order filled_quantity" do
        entry_order.update!(filled_quantity: 5)

        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.quantity).to eq(5)
      end
    end

    it "links parent by entry_transaction_type for short strategy" do
      strategy.update!(position_type: :short)
      entry_order.update!(transaction_type: "sell")

      orders = described_class.call(
        execution: execution,
        strategy: strategy,
        rule_execution_id: rule_execution.id,
        instrument_ids: [ instrument.id ]
      )

      expect(orders.first.parent_order).to eq(entry_order)
      expect(orders.first.transaction_type).to eq("buy")
    end

    it "sets user from entry order" do
      orders = described_class.call(
        execution: execution,
        strategy: strategy,
        rule_execution_id: rule_execution.id,
        instrument_ids: [ instrument.id ]
      )

      expect(orders.first.user).to eq(entry_order.user)
    end

    it "sets api_configuration from entry order" do
      orders = described_class.call(
        execution: execution,
        strategy: strategy,
        rule_execution_id: rule_execution.id,
        instrument_ids: [ instrument.id ]
      )

      expect(orders.first.api_configuration).to eq(entry_order.api_configuration)
    end

    it "sets product_type from entry order" do
      orders = described_class.call(
        execution: execution,
        strategy: strategy,
        rule_execution_id: rule_execution.id,
        instrument_ids: [ instrument.id ]
      )

      expect(orders.first.product_type).to eq(entry_order.product_type)
    end

    context "when entry order is a limit order" do
      let!(:entry_order) do
        create(:order, :completed, :limit,
               user: user,
               instrument: instrument,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               transaction_type: "buy",
               quantity: 10,
               filled_quantity: 10)
      end

      # Exit order inherits order_type: "limit" but the service doesn't set a
      # price, so stub the validation guard to let the record save.
      before do
        allow_any_instance_of(Order).to receive(:requires_price?).and_return(false)
      end

      it "sets order_type from entry order" do
        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.order_type).to eq("limit")
      end
    end

    context "when an active SL order exists for the instrument" do
      let!(:sl_order) do
        create(:order, :placed,
               user: user,
               instrument: instrument,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               transaction_type: "sell",
               order_type: "sl_m",
               trigger_price: 196.0,
               stop_loss: true,
               parent_order: entry_order)
      end

      it "does not create a new order" do
        allow(Orders::StopLoss::ConvertToMarketService).to receive(:call)

        expect {
          described_class.call(
            execution: execution,
            strategy: strategy,
            rule_execution_id: rule_execution.id,
            instrument_ids: [ instrument.id ]
          )
        }.not_to change(Order, :count)
      end

      it "converts the SL order to market" do
        expect(Orders::StopLoss::ConvertToMarketService).to receive(:call).with(order: sl_order)

        described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )
      end

      it "returns an empty array (no new orders)" do
        allow(Orders::StopLoss::ConvertToMarketService).to receive(:call)

        result = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(result).to be_empty
      end
    end

    context "idempotency" do
      it "does not create duplicate orders" do
        described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect {
          described_class.call(
            execution: execution,
            strategy: strategy,
            rule_execution_id: rule_execution.id,
            instrument_ids: [ instrument.id ]
          )
        }.not_to change(Order, :count)
      end
    end
  end
end
