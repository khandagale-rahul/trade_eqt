require "rails_helper"
require "sidekiq/testing"

RSpec.describe Orders::EntryExecutionJob, type: :job do
  describe "#perform" do
    it "includes Sidekiq::Job" do
      expect(described_class.ancestors).to include(Sidekiq::Job)
    end

    it "can be enqueued" do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear
        Sidekiq.redis { |conn| conn.flushdb }

        expect { described_class.perform_async(1, 1, [ 1, 2 ]) }.to change(described_class.jobs, :size).by(1)
      end
    end

    context "with live mode" do
      let(:user) { create(:user) }
      let(:api_config) do
        create(:api_configuration, :authorized,
               user: user,
               api_key: "test_key",
               api_secret: "test_secret")
      end
      let(:strategy) do
        create(:strategy, :custom, :live,
               user: user,
               api_configuration: api_config,
               daily_max_entry: 10)
      end
      let(:execution) { Strategies::Execution.create!(strategy: strategy, initiated_at: Time.current) }
      let(:instrument) { create(:instrument, :tradeable) }
      let(:rule_execution) do
        execution.entry_rule_executions.create!(executed_raw_rule: strategy.entry_rule, execution_time_in_seconds: 0.5)
      end

      before do
        stub_request(:post, "https://api.kite.trade/orders/regular")
          .to_return(
            status: 200,
            body: { status: "success", data: { order_id: "220101000001" } }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "creates an order for each instrument" do
        _rule_exec = rule_execution
        _inst = instrument

        expect {
          described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
        }.to change(Order, :count).by(1)
      end

      it "places the order via PlaceService" do
        expect(Orders::PlaceService).to receive(:call).and_call_original

        described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
      end

      it "creates a buy order (long strategy)" do
        described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])

        order = Order.last
        expect(order).to be_transaction_type_buy
        expect(order.strategy).to eq(strategy)
        expect(order.strategies_execution).to eq(execution)
      end

      it "respects the daily_max_entry limit" do
        strategy.update!(daily_max_entry: 1)
        instruments = create_list(:instrument, 3, :tradeable)

        described_class.new.perform(execution.id, rule_execution.id, instruments.map(&:id))

        expect(Order.count).to eq(1)
      end

      it "sets the order tag with order id" do
        described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])

        order = Order.last
        expect(order.tag).to eq(order.id.to_s)
      end
    end

    context "with simulation mode" do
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
        execution.entry_rule_executions.create!(executed_raw_rule: strategy.entry_rule, execution_time_in_seconds: 0.5)
      end

      before do
        stub_request(:get, /api\.kite\.trade\/quote\/ltp/)
          .to_return(
            status: 200,
            body: { status: "success", data: {} }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "creates order records" do
        _rule_exec = rule_execution
        _inst = instrument

        expect {
          described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
        }.to change(Order, :count).by(1)
      end

      it "does NOT call PlaceService" do
        expect(Orders::PlaceService).not_to receive(:call)

        described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
      end

      it "marks orders as completed" do
        described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])

        order = Order.last
        expect(order.status).to eq("completed")
      end

      it "sets filled_quantity to order quantity" do
        described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])

        order = Order.last
        expect(order.filled_quantity).to eq(order.quantity)
      end

      it "skips API authorization check" do
        api_config.update_columns(oauth_authorized_at: nil, access_token: nil)

        expect {
          described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
        }.to change(Order, :count).by(1)
      end
    end

    context "when API configuration is not authorized" do
      let(:user) { create(:user) }
      let(:api_config) do
        create(:api_configuration,
               user: user,
               oauth_authorized_at: nil,
               access_token: nil)
      end
      let(:strategy) do
        create(:strategy, :custom, :live,
               user: user,
               api_configuration: api_config)
      end
      let(:execution) { Strategies::Execution.create!(strategy: strategy, initiated_at: Time.current) }
      let(:instrument) { create(:instrument, :tradeable) }
      let(:rule_execution) do
        execution.entry_rule_executions.create!(executed_raw_rule: strategy.entry_rule, execution_time_in_seconds: 0.5)
      end

      it "returns early without creating orders" do
        expect {
          described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
        }.not_to change(Order, :count)
      end
    end

    context "when API token is expired" do
      let(:user) { create(:user) }
      let(:api_config) do
        create(:api_configuration, :authorized,
               user: user,
               token_expires_at: 1.day.ago)
      end
      let(:strategy) do
        create(:strategy, :custom, :live,
               user: user,
               api_configuration: api_config)
      end
      let(:execution) { Strategies::Execution.create!(strategy: strategy, initiated_at: Time.current) }
      let(:instrument) { create(:instrument, :tradeable) }
      let(:rule_execution) do
        execution.entry_rule_executions.create!(executed_raw_rule: strategy.entry_rule, execution_time_in_seconds: 0.5)
      end

      after { TradeEqt.redis.del("token_expiry_notified:#{api_config.id}:#{Date.current}") }

      it "returns early without creating orders" do
        expect {
          described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
        }.not_to change(Order, :count)
      end

      it "sends a token expiry notification" do
        user.update!(telegram_notification_enabled: true, telegram_chat_id: "123456789")

        expect {
          described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
        }.to change(OrderNotification, :count).by(1)

        notification = OrderNotification.last
        expect(notification.notifiable).to eq(strategy)
        expect(notification.recipient).to eq(user)
        expect(notification.message).to include(strategy.name)
      end

      it "deduplicates: sends notification only once per api_config per day" do
        user.update!(telegram_notification_enabled: true, telegram_chat_id: "123456789")

        expect {
          described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
          described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
        }.to change(OrderNotification, :count).by(1)
      end

      it "does not send notification when telegram is disabled" do
        user.update!(telegram_notification_enabled: false)

        expect {
          described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
        }.not_to change(OrderNotification, :count)
      end
    end

    context "when order placement fails" do
      let(:user) { create(:user) }
      let(:api_config) do
        create(:api_configuration, :authorized,
               user: user,
               api_key: "test_key",
               api_secret: "test_secret")
      end
      let(:strategy) do
        create(:strategy, :custom, :live,
               user: user,
               api_configuration: api_config)
      end
      let(:execution) { Strategies::Execution.create!(strategy: strategy, initiated_at: Time.current) }
      let(:instrument) { create(:instrument, :tradeable) }
      let(:rule_execution) do
        execution.entry_rule_executions.create!(executed_raw_rule: strategy.entry_rule, execution_time_in_seconds: 0.5)
      end

      before do
        stub_request(:post, "https://api.kite.trade/orders/regular")
          .to_return(
            status: 400,
            body: { status: "error", message: "Insufficient margin" }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
        stub_request(:get, "https://api.kite.trade/orders")
          .to_return(
            status: 200,
            body: { status: "success", data: [] }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "does not raise an error but logs it" do
        expect {
          described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
        }.not_to raise_error
      end

      it "still creates the order but it will be rejected" do
        described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])

        order = Order.last
        expect(order.status).to eq("rejected")
      end
    end

    context "when unexpected error occurs during placement" do
      let(:user) { create(:user) }
      let(:api_config) do
        create(:api_configuration, :authorized,
               user: user,
               api_key: "test_key",
               api_secret: "test_secret")
      end
      let(:strategy) do
        create(:strategy, :custom, :live,
               user: user,
               api_configuration: api_config)
      end
      let(:execution) { Strategies::Execution.create!(strategy: strategy, initiated_at: Time.current) }
      let(:instrument) { create(:instrument, :tradeable) }
      let(:rule_execution) do
        execution.entry_rule_executions.create!(executed_raw_rule: strategy.entry_rule, execution_time_in_seconds: 0.5)
      end

      before do
        allow(Orders::PlaceService).to receive(:call).and_raise(RuntimeError, "Network timeout")
      end

      it "marks the order as rejected with error message" do
        described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])

        order = Order.last
        expect(order.status).to eq("rejected")
        expect(order.status_message).to include("Internal error: Network timeout")
      end
    end

    context "duplicate order prevention" do
      let(:user) { create(:user) }
      let(:api_config) do
        create(:api_configuration, :authorized,
               user: user,
               api_key: "test_key",
               api_secret: "test_secret")
      end
      let(:strategy) do
        create(:strategy, :custom, :live,
               user: user,
               api_configuration: api_config,
               daily_max_entry: 10)
      end
      let(:execution) { Strategies::Execution.create!(strategy: strategy, initiated_at: Time.current) }
      let(:instrument) { create(:instrument, :tradeable) }
      let(:rule_execution) do
        execution.entry_rule_executions.create!(executed_raw_rule: strategy.entry_rule, execution_time_in_seconds: 0.5)
      end

      before do
        stub_request(:post, "https://api.kite.trade/orders/regular")
          .to_return(
            status: 200,
            body: { status: "success", data: { order_id: "220101000001" } }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "skips instruments that already have an order" do
        _rule_exec = rule_execution

        create(:order,
               user: user,
               instrument: instrument,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               transaction_type: "buy")

        expect {
          described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
        }.not_to change(Order, :count)
      end

      it "is idempotent - running twice creates only one order" do
        _rule_exec = rule_execution
        _inst = instrument

        expect {
          described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
          described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
        }.to change(Order, :count).by(1)
      end
    end
  end
end
