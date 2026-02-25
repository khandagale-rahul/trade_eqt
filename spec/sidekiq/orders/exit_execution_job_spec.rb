require "rails_helper"
require "sidekiq/testing"

RSpec.describe Orders::ExitExecutionJob, type: :job do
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
               exit_order_type: :market,
               daily_max_entry: 10)
      end
      let(:execution) { Strategies::Execution.create!(strategy: strategy, initiated_at: Time.current) }
      let(:instrument) { create(:instrument, :tradeable) }
      let(:rule_execution) do
        execution.exit_rule_executions.create!(executed_raw_rule: strategy.exit_rule, execution_time_in_seconds: 0.5)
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
        stub_request(:post, "https://api.kite.trade/orders/regular")
          .to_return(
            status: 200,
            body: { status: "success", data: { order_id: "220101000001" } }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "creates a sell order (long strategy)" do
        described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])

        order = Order.last
        expect(order).to be_transaction_type_sell
      end

      it "places the order via PlaceService" do
        expect(Orders::PlaceService).to receive(:call).and_call_original

        described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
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
               exit_order_type: :market,
               daily_max_entry: 10)
      end
      let(:execution) { Strategies::Execution.create!(strategy: strategy, initiated_at: Time.current) }
      let(:instrument) { create(:instrument, :tradeable) }
      let(:rule_execution) do
        execution.exit_rule_executions.create!(executed_raw_rule: strategy.exit_rule, execution_time_in_seconds: 0.5)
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
        stub_request(:get, /api\.kite\.trade\/quote\/ltp/)
          .to_return(
            status: 200,
            body: { status: "success", data: {} }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "creates a sell order and marks as completed" do
        described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])

        order = Order.last
        expect(order).to be_transaction_type_sell
        expect(order.status).to eq("completed")
      end

      it "does NOT call PlaceService" do
        expect(Orders::PlaceService).not_to receive(:call)

        described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
      end
    end

    context "exit order parent linking" do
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
      let(:instrument) { create(:instrument, :tradeable) }
      let(:entry_rule_execution) do
        execution.entry_rule_executions.create!(executed_raw_rule: strategy.entry_rule, execution_time_in_seconds: 0.5)
      end
      let(:exit_rule_execution) do
        execution.exit_rule_executions.create!(executed_raw_rule: strategy.exit_rule, execution_time_in_seconds: 0.5)
      end

      before do
        stub_request(:get, /api\.kite\.trade\/quote\/ltp/)
          .to_return(
            status: 200,
            body: { status: "success", data: {} }.to_json,
            headers: { "Content-Type" => "application/json" }
          )
      end

      it "sets parent_order_id on exit orders to the corresponding entry order" do
        # Create entry order first via EntryExecutionJob
        Orders::EntryExecutionJob.new.perform(execution.id, entry_rule_execution.id, [ instrument.id ])
        entry_order = Order.find_by(strategies_execution: execution, instrument: instrument, transaction_type: "buy")

        # Create exit order
        described_class.new.perform(execution.id, exit_rule_execution.id, [ instrument.id ])
        exit_order = Order.find_by(strategies_execution: execution, instrument: instrument, transaction_type: "sell")

        expect(exit_order.parent_order).to eq(entry_order)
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
        execution.exit_rule_executions.create!(executed_raw_rule: strategy.exit_rule, execution_time_in_seconds: 0.5)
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
        create(:api_configuration,
               user: user,
               oauth_authorized_at: 2.days.ago,
               access_token: "expired_token",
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
        execution.exit_rule_executions.create!(executed_raw_rule: strategy.exit_rule, execution_time_in_seconds: 0.5)
      end

      it "returns early without creating orders" do
        expect {
          described_class.new.perform(execution.id, rule_execution.id, [ instrument.id ])
        }.not_to change(Order, :count)
      end
    end
  end
end
