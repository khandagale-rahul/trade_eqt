require "rails_helper"
require "sidekiq/testing"

RSpec.describe Orders::CancelParentEntryJob, type: :job do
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
    create(:order, :open,
           user: user,
           api_configuration: api_config,
           strategy: strategy,
           strategies_execution: execution,
           instrument: instrument,
           transaction_type: "buy",
           quantity: 100,
           filled_quantity: 50,
           average_price: 200.0)
  end
  let(:exit_order) do
    create(:order, :completed, :sell,
           user: user,
           api_configuration: api_config,
           strategy: strategy,
           strategies_execution: execution,
           instrument: instrument,
           parent_order: entry_order,
           quantity: 50,
           filled_quantity: 50,
           average_price: 195.0)
  end

  describe "#perform" do
    it "can be enqueued" do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear

        expect { described_class.perform_async(1) }.to change(described_class.jobs, :size).by(1)
      end
    end

    context "when parent entry is open with pending quantity" do
      it "cancels the parent entry order" do
        expect(Orders::CancelService).to receive(:call).with(order: entry_order)
        described_class.new.perform(exit_order.id)
      end
    end

    context "when parent entry is placed with pending quantity" do
      before { entry_order.update_columns(status: "placed") }

      it "cancels the parent entry order" do
        expect(Orders::CancelService).to receive(:call).with(order: entry_order)
        described_class.new.perform(exit_order.id)
      end
    end

    context "when parent entry is trigger_pending with pending quantity" do
      before { entry_order.update_columns(status: "trigger_pending") }

      it "cancels the parent entry order" do
        expect(Orders::CancelService).to receive(:call).with(order: entry_order)
        described_class.new.perform(exit_order.id)
      end
    end

    context "when parent entry is already completed" do
      before { entry_order.update_columns(status: "completed", filled_quantity: 100) }

      it "does not cancel" do
        expect(Orders::CancelService).not_to receive(:call)
        described_class.new.perform(exit_order.id)
      end
    end

    context "when parent entry is already cancelled" do
      before { entry_order.update_columns(status: "cancelled") }

      it "does not cancel" do
        expect(Orders::CancelService).not_to receive(:call)
        described_class.new.perform(exit_order.id)
      end
    end

    context "when parent entry is fully filled" do
      before { entry_order.update_columns(filled_quantity: 100) }

      it "does not cancel" do
        expect(Orders::CancelService).not_to receive(:call)
        described_class.new.perform(exit_order.id)
      end
    end

    context "when exit order has no parent" do
      let(:orphan_order) do
        create(:order, :completed,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument,
               transaction_type: "buy")
      end

      it "does not cancel" do
        expect(Orders::CancelService).not_to receive(:call)
        described_class.new.perform(orphan_order.id)
      end
    end

    context "when CancelService raises CancellationError" do
      before do
        allow(Orders::CancelService).to receive(:call)
          .and_raise(Orders::CancelService::CancellationError, "API error")
      end

      it "does not re-raise the error" do
        expect { described_class.new.perform(exit_order.id) }.not_to raise_error
      end

      it "captures exception via Sentry" do
        expect(Sentry).to receive(:capture_exception)
        described_class.new.perform(exit_order.id)
      end
    end

    context "when order is not found" do
      it "does not raise an error" do
        expect { described_class.new.perform(999999) }.not_to raise_error
      end
    end
  end
end
