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
      expect(order.tag).to be_nil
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

    context "fixed mode" do
      before { strategy.update!(quantity_mode: :fixed, quantity: 10) }

      it "uses strategy.quantity directly" do
        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.quantity).to eq(10)
      end

      it "does not require LTP from Redis" do
        TradeEqt.redis.del("ltp:#{instrument.id}")

        expect {
          described_class.call(
            execution: execution,
            strategy: strategy,
            rule_execution_id: rule_execution.id,
            instrument_ids: [ instrument.id ]
          )
        }.to change(Order, :count).by(1)
      end
    end

    context "margin_based mode" do
      before do
        strategy.update!(quantity_mode: :margin_based, quantity: nil, max_margin_per_order: 5000)
        TradeEqt.redis.set("ltp:#{instrument.id}", "500.0")
      end
      after { TradeEqt.redis.del("ltp:#{instrument.id}") }

      it "calculates quantity from floor(max_margin_per_order / LTP)" do
        # floor(5000 / 500) = 10
        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.quantity).to eq(10)
      end

      it "skips order when LTP is unavailable from Redis" do
        TradeEqt.redis.del("ltp:#{instrument.id}")

        expect {
          described_class.call(
            execution: execution,
            strategy: strategy,
            rule_execution_id: rule_execution.id,
            instrument_ids: [ instrument.id ]
          )
        }.not_to change(Order, :count)
      end

      it "skips order when calculated quantity is 0 (LTP exceeds max margin)" do
        strategy.update!(max_margin_per_order: 100) # floor(100/500) = 0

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

    context "margin_capped mode" do
      before do
        strategy.update!(quantity_mode: :margin_capped, quantity: 5, max_margin_per_order: 5000)
        TradeEqt.redis.set("ltp:#{instrument.id}", "500.0")
      end
      after { TradeEqt.redis.del("ltp:#{instrument.id}") }

      it "uses full quantity when LTP × quantity is within the limit" do
        # LTP 500 × 5 = 2500 ≤ 5000, so quantity stays at 5
        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.quantity).to eq(5)
      end

      it "reduces quantity when LTP × quantity exceeds the limit" do
        strategy.update!(quantity: 20)
        # LTP 500, max_margin 5000 → max_qty = floor(5000/500) = 10; min(20,10) = 10

        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.quantity).to eq(10)
      end

      it "skips order when adjusted quantity is 0 (LTP exceeds max margin for 1 share)" do
        strategy.update!(max_margin_per_order: 100) # floor(100/500) = 0; min(5,0) = 0

        expect {
          described_class.call(
            execution: execution,
            strategy: strategy,
            rule_execution_id: rule_execution.id,
            instrument_ids: [ instrument.id ]
          )
        }.not_to change(Order, :count)
      end

      it "returns empty orders when skipped due to margin limit" do
        strategy.update!(max_margin_per_order: 100)

        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders).to be_empty
      end

      it "skips order when LTP is unavailable from Redis" do
        TradeEqt.redis.del("ltp:#{instrument.id}")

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
