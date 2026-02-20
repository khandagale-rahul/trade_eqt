require "rails_helper"

RSpec.describe Orders::EntryOrderCreator do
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
    execution.entry_rule_executions.create!(
      executed_raw_rule: strategy.entry_rule,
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

    it "creates a buy order for long strategy" do
      orders = described_class.call(
        execution: execution,
        strategy: strategy,
        rule_execution_id: rule_execution.id,
        instrument_ids: [ instrument.id ]
      )

      expect(orders.first.transaction_type).to eq("buy")
    end

    it "creates a sell order for short strategy" do
      strategy.update!(position_type: :short)

      orders = described_class.call(
        execution: execution,
        strategy: strategy,
        rule_execution_id: rule_execution.id,
        instrument_ids: [ instrument.id ]
      )

      expect(orders.first.transaction_type).to eq("sell")
    end

    it "sets correct order attributes" do
      orders = described_class.call(
        execution: execution,
        strategy: strategy,
        rule_execution_id: rule_execution.id,
        instrument_ids: [ instrument.id ]
      )

      order = orders.first
      expect(order.user).to eq(user)
      expect(order.strategy).to eq(strategy)
      expect(order.strategies_execution).to eq(execution)
      expect(order.quantity).to eq(strategy.quantity)
      expect(order.order_type).to eq("market")
      expect(order.product_type).to eq("intraday")
      expect(order.validity).to eq("day")
      expect(order.tag).to eq("ST#{strategy.id}"[0, 20])
    end

    it "respects the daily_max_entry limit" do
      strategy.update!(daily_max_entry: 1)
      instruments = create_list(:instrument, 3, :tradeable)
      instruments.each do |inst|
        RuleExecutions::Instrument.create!(rule_execution: rule_execution, instrument: inst)
      end

      orders = described_class.call(
        execution: execution,
        strategy: strategy,
        rule_execution_id: rule_execution.id,
        instrument_ids: instruments.map(&:id)
      )

      expect(orders.size).to eq(1)
    end

    it "returns empty array when daily max is reached" do
      strategy.update!(daily_max_entry: 0)

      orders = described_class.call(
        execution: execution,
        strategy: strategy,
        rule_execution_id: rule_execution.id,
        instrument_ids: [ instrument.id ]
      )

      expect(orders).to be_empty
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

      it "returns empty array for existing orders" do
        described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders).to be_empty
      end
    end
  end
end
