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
           exit_order_type: :market,
           daily_max_entry: 10)
  end
  let(:execution) { Strategies::Execution.create!(strategy: strategy, initiated_at: Time.current) }
  let(:instrument) { create(:instrument, :tradeable, tick_size: 0.05) }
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

    context "when strategy exit_order_type is sl_m" do
      let(:strategy) do
        create(:strategy, :custom, :simulation,
               user: user,
               api_configuration: api_config,
               exit_order_type: :sl_m,
               daily_max_entry: 10)
      end

      before { TradeEqt.redis.set("ltp:#{instrument.id}", "300.0") }
      after  { TradeEqt.redis.del("ltp:#{instrument.id}") }

      it "sets order_type to sl_m" do
        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.order_type).to eq("sl_m")
      end

      it "sets trigger_price for long exit (SELL) as ltp * 0.999" do
        # long exit = SELL; trigger = 300.0 * 0.999 = 299.7
        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.trigger_price).to eq(299.7)
        expect(orders.first.price).to be_nil
      end

      it "sets trigger_price for short exit (BUY) as ltp * 1.001" do
        strategy.update!(position_type: :short)
        entry_order.update!(transaction_type: "sell")
        # short exit = BUY; trigger = 300.0 * 1.001 = 300.3
        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.trigger_price).to eq(300.3)
      end

      it "skips order when LTP is unavailable" do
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

    context "when strategy exit_order_type is sl" do
      let(:strategy) do
        create(:strategy, :custom, :simulation,
               user: user,
               api_configuration: api_config,
               exit_order_type: :sl,
               daily_max_entry: 10)
      end

      before { TradeEqt.redis.set("ltp:#{instrument.id}", "300.0") }
      after  { TradeEqt.redis.del("ltp:#{instrument.id}") }

      it "sets order_type to sl" do
        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.order_type).to eq("sl")
      end

      it "sets trigger and price for long exit (SELL)" do
        # trigger = 300.0 * 0.999 = 299.7; price = 299.7 * 0.995 = 298.2015 → 298.2
        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.trigger_price).to eq(299.7)
        expect(orders.first.price).to eq(298.2)
      end

      it "sets trigger and price for short exit (BUY)" do
        strategy.update!(position_type: :short)
        entry_order.update!(transaction_type: "sell")
        # trigger = 300.0 * 1.001 = 300.3; price = 300.3 * 1.005 = 301.8015 → ceil to 0.05 = 301.85
        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.trigger_price).to eq(300.3)
        expect(orders.first.price).to eq(301.85)
      end
    end

    context "when strategy exit_order_type is limit" do
      let(:strategy) do
        create(:strategy, :custom, :simulation,
               user: user,
               api_configuration: api_config,
               exit_order_type: :limit,
               daily_max_entry: 10)
      end

      before { TradeEqt.redis.set("ltp:#{instrument.id}", "300.0") }
      after  { TradeEqt.redis.del("ltp:#{instrument.id}") }

      it "sets order_type to limit" do
        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.order_type).to eq("limit")
      end

      it "sets price for long exit (SELL) as ltp * 0.999" do
        # long exit = SELL; price = 300.0 * 0.999 = 299.7
        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.price).to eq(299.7)
      end

      it "sets price for short exit (BUY) as ltp * 1.001" do
        strategy.update!(position_type: :short)
        entry_order.update!(transaction_type: "sell")
        # short exit = BUY; price = 300.0 * 1.001 = 300.3
        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.price).to eq(300.3)
      end

      it "rounds long exit price down to tick size" do
        TradeEqt.redis.set("ltp:#{instrument.id}", "300.1")
        # 300.1 * 0.999 = 299.7999 → floor to nearest 0.05 = 299.75
        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.price).to eq(299.75)
      end

      it "rounds short exit price up to tick size" do
        strategy.update!(position_type: :short)
        entry_order.update!(transaction_type: "sell")
        TradeEqt.redis.set("ltp:#{instrument.id}", "300.1")
        # 300.1 * 1.001 = 300.4001 → ceil to nearest 0.05 = 300.45
        orders = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(orders.first.price).to eq(300.45)
      end

      it "skips order when LTP is unavailable" do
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

    context "when an active SL order exists for the instrument (simulation strategy)" do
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

      before { TradeEqt.redis.set("ltp:#{instrument.id}", "195.0") }
      after  { TradeEqt.redis.del("ltp:#{instrument.id}") }

      it "does not create a new order" do
        expect {
          described_class.call(
            execution: execution,
            strategy: strategy,
            rule_execution_id: rule_execution.id,
            instrument_ids: [ instrument.id ]
          )
        }.not_to change(Order, :count)
      end

      it "fills the SL order locally (status completed, order_type market)" do
        described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        sl_order.reload
        expect(sl_order.status).to eq("completed")
        expect(sl_order.order_type).to eq("market")
        expect(sl_order.trigger_price).to be_nil
        expect(sl_order.filled_quantity).to eq(entry_order.filled_quantity)
        expect(sl_order.average_price).to eq(195.0)
      end

      it "does not call ConvertToMarketService (no broker for simulation)" do
        expect(Orders::StopLoss::ConvertToMarketService).not_to receive(:call)
        described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )
      end

      it "does not call CancelService on the entry order" do
        expect(Orders::CancelService).not_to receive(:call)
        described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )
      end

      it "returns an empty array (no new orders)" do
        result = described_class.call(
          execution: execution,
          strategy: strategy,
          rule_execution_id: rule_execution.id,
          instrument_ids: [ instrument.id ]
        )

        expect(result).to be_empty
      end

      context "when LTP is unavailable — falls back to entry avg_price" do
        before { TradeEqt.redis.del("ltp:#{instrument.id}") }

        it "fills SL at entry average_price" do
          described_class.call(
            execution: execution,
            strategy: strategy,
            rule_execution_id: rule_execution.id,
            instrument_ids: [ instrument.id ]
          )

          expect(sl_order.reload.average_price).to eq(entry_order.average_price.to_f)
        end
      end
    end

    context "when an active SL order exists for the instrument (live strategy)" do
      let(:live_strategy) do
        create(:strategy, :custom, :live,
               user: user,
               api_configuration: api_config,
               exit_order_type: :market,
               daily_max_entry: 10)
      end
      let(:live_execution) { Strategies::Execution.create!(strategy: live_strategy, initiated_at: Time.current) }
      let!(:live_entry_order) do
        create(:order, :completed,
               user: user,
               instrument: instrument,
               api_configuration: api_config,
               strategy: live_strategy,
               strategies_execution: live_execution,
               transaction_type: "buy",
               quantity: 10,
               filled_quantity: 10)
      end
      let!(:live_rule_execution) do
        live_execution.exit_rule_executions.create!(
          executed_raw_rule: live_strategy.exit_rule,
          execution_time_in_seconds: 0.5
        )
      end
      let!(:live_sl_order) do
        create(:order, :placed,
               user: user,
               instrument: instrument,
               api_configuration: api_config,
               strategy: live_strategy,
               strategies_execution: live_execution,
               transaction_type: "sell",
               order_type: "sl_m",
               trigger_price: 196.0,
               stop_loss: true,
               parent_order: live_entry_order)
      end

      before do
        RuleExecutions::Instrument.create!(rule_execution: live_rule_execution, instrument: instrument)
      end

      it "converts the SL order to market via ConvertToMarketService" do
        expect(Orders::StopLoss::ConvertToMarketService).to receive(:call)
          .with(order: live_sl_order, quantity: live_entry_order.filled_quantity)

        described_class.call(
          execution: live_execution,
          strategy: live_strategy,
          rule_execution_id: live_rule_execution.id,
          instrument_ids: [ instrument.id ]
        )
      end

      context "when entry order is still active (partially filled)" do
        before do
          live_entry_order.update!(status: "open", filled_quantity: 5, quantity: 10)
        end

        it "cancels the entry order before converting SL to market" do
          expect(Orders::CancelService).to receive(:call).with(order: live_entry_order).ordered
          expect(Orders::StopLoss::ConvertToMarketService).to receive(:call)
            .with(order: live_sl_order, quantity: 5).ordered

          described_class.call(
            execution: live_execution,
            strategy: live_strategy,
            rule_execution_id: live_rule_execution.id,
            instrument_ids: [ instrument.id ]
          )
        end

        it "still converts the SL order to market when entry cancellation fails" do
          allow(Orders::CancelService).to receive(:call)
            .and_raise(Orders::CancelService::CancellationError, "broker error")

          expect(Orders::StopLoss::ConvertToMarketService).to receive(:call)
            .with(order: live_sl_order, quantity: 5)

          described_class.call(
            execution: live_execution,
            strategy: live_strategy,
            rule_execution_id: live_rule_execution.id,
            instrument_ids: [ instrument.id ]
          )
        end
      end

      context "when SL conversion fails" do
        before do
          allow(Orders::StopLoss::ConvertToMarketService).to receive(:call)
            .and_raise(RuntimeError, "order already executed")
        end

        it "does not raise" do
          expect {
            described_class.call(
              execution: live_execution,
              strategy: live_strategy,
              rule_execution_id: live_rule_execution.id,
              instrument_ids: [ instrument.id ]
            )
          }.not_to raise_error
        end

        it "creates an OrderNotification on the SL order when telegram is enabled" do
          user.update!(telegram_notification_enabled: true, telegram_chat_id: "123456789")

          expect {
            described_class.call(
              execution: live_execution,
              strategy: live_strategy,
              rule_execution_id: live_rule_execution.id,
              instrument_ids: [ instrument.id ]
            )
          }.to change { live_sl_order.order_notifications.count }.by(1)
        end

        it "does not create notification when telegram is disabled" do
          user.update!(telegram_notification_enabled: false)

          expect {
            described_class.call(
              execution: live_execution,
              strategy: live_strategy,
              rule_execution_id: live_rule_execution.id,
              instrument_ids: [ instrument.id ]
            )
          }.not_to change(OrderNotification, :count)
        end

        it "survives when notification creation itself fails" do
          user.update!(telegram_notification_enabled: true, telegram_chat_id: "123456789")
          allow_any_instance_of(Order).to receive(:order_notifications).and_raise(RuntimeError, "db error")

          expect {
            described_class.call(
              execution: live_execution,
              strategy: live_strategy,
              rule_execution_id: live_rule_execution.id,
              instrument_ids: [ instrument.id ]
            )
          }.not_to raise_error
        end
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
