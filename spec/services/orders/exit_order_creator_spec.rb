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

      orders = described_class.call(
        execution: execution,
        strategy: strategy,
        rule_execution_id: rule_execution.id,
        instrument_ids: [ instrument.id ]
      )

      expect(orders.first.transaction_type).to eq("buy")
    end

    it "links parent_order to the entry order" do
      entry_order = create(:order, :completed,
                           user: user,
                           instrument: instrument,
                           api_configuration: api_config,
                           strategy: strategy,
                           strategies_execution: execution,
                           transaction_type: "buy")

      orders = described_class.call(
        execution: execution,
        strategy: strategy,
        rule_execution_id: rule_execution.id,
        instrument_ids: [ instrument.id ]
      )

      expect(orders.first.parent_order).to eq(entry_order)
    end

    it "sets parent_order_id to nil when no entry order exists" do
      orders = described_class.call(
        execution: execution,
        strategy: strategy,
        rule_execution_id: rule_execution.id,
        instrument_ids: [ instrument.id ]
      )

      expect(orders.first.parent_order_id).to be_nil
    end

    context "exit order quantity" do
      it "uses entry_order filled_quantity when entry has fills" do
        create(:order, :open,
               user: user,
               instrument: instrument,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               transaction_type: "buy",
               quantity: 10,
               filled_quantity: 5)

        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.quantity).to eq(5)
      end

      it "falls back to strategy quantity when no entry order exists" do
        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.quantity).to eq(strategy.quantity)
      end
    end

    it "links parent by entry_transaction_type for short strategy" do
      strategy.update!(position_type: :short)

      entry_order = create(:order, :completed,
                           user: user,
                           instrument: instrument,
                           api_configuration: api_config,
                           strategy: strategy,
                           strategies_execution: execution,
                           transaction_type: "sell")

      orders = described_class.call(
        execution: execution,
        strategy: strategy,
        rule_execution_id: rule_execution.id,
        instrument_ids: [ instrument.id ]
      )

      expect(orders.first.parent_order).to eq(entry_order)
      expect(orders.first.transaction_type).to eq("buy")
    end

    context "when an active SL order exists for the instrument" do
      let(:entry_order) do
        create(:order, :completed,
               user: user,
               instrument: instrument,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               transaction_type: "buy")
      end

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
