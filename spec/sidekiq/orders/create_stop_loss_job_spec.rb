require "rails_helper"
require "sidekiq/testing"

RSpec.describe Orders::CreateStopLossJob, type: :job do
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

  describe "#perform" do
    it "can be enqueued" do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear

        expect { described_class.perform_async(1) }.to change(described_class.jobs, :size).by(1)
      end
    end

    context "with eligible entry order" do
      before do
        entry_order
        allow(Orders::PlaceService).to receive(:call)
      end

      it "calls StopLossOrderCreator" do
        expect(Orders::StopLossOrderCreator).to receive(:call).with(entry_order: entry_order).and_call_original

        described_class.new.perform(entry_order.id)
      end

      it "places the created SL order" do
        sl_order = build_stubbed(:order)
        allow(Orders::StopLossOrderCreator).to receive(:call).and_return(sl_order)

        expect(Orders::PlaceService).to receive(:call).with(order: sl_order)

        described_class.new.perform(entry_order.id)
      end

      it "creates an SL order in the DB" do
        expect {
          described_class.new.perform(entry_order.id)
        }.to change(Order, :count).by(1)
      end
    end

    context "when order is not found" do
      it "does not raise an error" do
        expect { described_class.new.perform(999999) }.not_to raise_error
      end
    end

    context "when order is an exit order (has parent)" do
      let(:exit_order) do
        create(:order, :completed, :sell,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument,
               parent_order: entry_order)
      end

      it "skips processing" do
        expect(Orders::StopLossOrderCreator).not_to receive(:call)

        described_class.new.perform(exit_order.id)
      end
    end

    context "when order is not completed" do
      let(:placed_entry_order) do
        create(:order, :placed,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument,
               transaction_type: "buy")
      end

      it "skips processing" do
        expect(Orders::StopLossOrderCreator).not_to receive(:call)

        described_class.new.perform(placed_entry_order.id)
      end
    end

    context "when strategy is not live" do
      let(:simulation_strategy) do
        create(:strategy, :custom, :simulation,
               user: user,
               api_configuration: api_config,
               stop_loss_enabled: true,
               stop_loss_percentage: 2.0)
      end
      let(:sim_execution) { create(:strategies_execution, strategy: simulation_strategy) }
      let(:sim_order) do
        create(:order, :completed,
               user: user,
               api_configuration: api_config,
               strategy: simulation_strategy,
               strategies_execution: sim_execution,
               instrument: instrument,
               transaction_type: "buy",
               filled_quantity: 5,
               average_price: 200.0)
      end

      it "skips processing" do
        expect(Orders::StopLossOrderCreator).not_to receive(:call)

        described_class.new.perform(sim_order.id)
      end
    end

    context "when stop_loss_enabled is false" do
      let(:no_sl_strategy) do
        create(:strategy, :custom, :live,
               user: user,
               api_configuration: api_config,
               stop_loss_enabled: false)
      end
      let(:no_sl_execution) { create(:strategies_execution, strategy: no_sl_strategy) }
      let(:no_sl_order) do
        create(:order, :completed,
               user: user,
               api_configuration: api_config,
               strategy: no_sl_strategy,
               strategies_execution: no_sl_execution,
               instrument: instrument,
               transaction_type: "buy",
               filled_quantity: 5,
               average_price: 200.0)
      end

      it "skips processing" do
        expect(Orders::StopLossOrderCreator).not_to receive(:call)

        described_class.new.perform(no_sl_order.id)
      end
    end

    context "idempotency guard: when active exit order already exists" do
      before do
        create(:order, :placed, :sell,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument,
               parent_order: entry_order)
      end

      it "skips creating another SL order" do
        expect(Orders::StopLossOrderCreator).not_to receive(:call)

        described_class.new.perform(entry_order.id)
      end
    end

    context "when PlaceService raises PlacementError" do
      before do
        allow(Orders::PlaceService).to receive(:call)
          .and_raise(Orders::PlaceService::PlacementError, "API error")
      end

      it "does not re-raise the error" do
        expect { described_class.new.perform(entry_order.id) }.not_to raise_error
      end

      it "captures exception via Sentry" do
        expect(Sentry).to receive(:capture_exception)

        described_class.new.perform(entry_order.id)
      end
    end
  end
end
