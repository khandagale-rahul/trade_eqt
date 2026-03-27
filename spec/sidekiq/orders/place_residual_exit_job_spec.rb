require "rails_helper"
require "sidekiq/testing"

RSpec.describe Orders::PlaceResidualExitJob, type: :job do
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
           quantity: 10,
           filled_quantity: 10,
           average_price: 200.0)
  end

  # SL order placed for 7 (partial fill), completed — 3 qty residual
  let(:sl_order) do
    create(:order,
           user: user,
           api_configuration: api_config,
           strategy: strategy,
           strategies_execution: execution,
           instrument: instrument,
           transaction_type: "sell",
           order_type: "sl_m",
           trigger_price: 196.0,
           stop_loss: true,
           status: "completed",
           quantity: 7,
           filled_quantity: 7,
           average_price: 196.0,
           parent_order: entry_order)
  end

  describe "#perform" do
    it "can be enqueued" do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear
        expect { described_class.perform_async(1) }.to change(described_class.jobs, :size).by(1)
      end
    end

    context "when SL order is not found" do
      it "does not raise an error" do
        expect { described_class.new.perform(999999) }.not_to raise_error
      end
    end

    context "when SL order is not yet completed" do
      before { sl_order.update_columns(status: "trigger_pending") }

      it "skips processing" do
        expect(Orders::PlaceService).not_to receive(:call)
        described_class.new.perform(sl_order.id)
      end
    end

    context "when strategy is simulation" do
      let(:strategy) do
        create(:strategy, :custom, :simulation,
               user: user,
               api_configuration: api_config,
               position_type: :long,
               stop_loss_enabled: true,
               stop_loss_percentage: 2.0)
      end

      it "skips processing" do
        expect(Orders::PlaceService).not_to receive(:call)
        described_class.new.perform(sl_order.id)
      end
    end

    context "when SL filled qty equals entry filled qty (no residual)" do
      before { entry_order.update_columns(filled_quantity: 7) }

      it "skips processing" do
        expect(Orders::PlaceService).not_to receive(:call)
        described_class.new.perform(sl_order.id)
      end
    end

    context "when SL filled qty exceeds entry filled qty" do
      before { entry_order.update_columns(filled_quantity: 5) }

      it "skips processing" do
        expect(Orders::PlaceService).not_to receive(:call)
        described_class.new.perform(sl_order.id)
      end
    end

    context "when there is a residual qty (happy path)" do
      before do
        sl_order  # forces entry_order + sl_order into DB before assertions
        allow(Orders::PlaceService).to receive(:call)
      end

      it "creates a market exit order for the residual qty" do
        expect {
          described_class.new.perform(sl_order.id)
        }.to change(Order, :count).by(1)

        residual = execution.exit_orders
          .where(instrument: instrument, stop_loss: false)
          .last
        expect(residual).to be_present
        expect(residual.quantity).to eq(3)
        expect(residual.order_type).to eq("market")
        expect(residual.transaction_type).to eq("sell")
      end

      it "calls PlaceService for the residual order" do
        expect(Orders::PlaceService).to receive(:call) do |order:|
          expect(order.quantity).to eq(3)
          expect(order.order_type).to eq("market")
          expect(order.stop_loss).to be false
        end
        described_class.new.perform(sl_order.id)
      end
    end

    context "when an active exit order already exists (race condition)" do
      before do
        # Simulate another job already placed a residual (not pending)
        allow(Orders::PlaceService).to receive(:call)
        create(:order, :open, :sell,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument,
               stop_loss: false,
               quantity: 3,
               filled_quantity: 0,
               parent_order: entry_order)
      end

      it "does not call PlaceService again" do
        expect(Orders::PlaceService).not_to receive(:call)
        described_class.new.perform(sl_order.id)
      end
    end

    context "when PlaceService raises PlacementError" do
      before do
        allow(Orders::PlaceService).to receive(:call)
          .and_raise(Orders::PlaceService::PlacementError, "Broker rejected")
      end

      it "does not re-raise the error" do
        expect { described_class.new.perform(sl_order.id) }.not_to raise_error
      end

      it "captures exception via ExceptionNotifier" do
        expect(ExceptionNotifier).to receive(:notify).with(instance_of(Orders::PlaceService::PlacementError))
        described_class.new.perform(sl_order.id)
      end

      context "when telegram is enabled" do
        before { user.update!(telegram_notification_enabled: true, telegram_chat_id: "123456789") }

        it "sends a failure notification" do
          expect {
            described_class.new.perform(sl_order.id)
          }.to change { sl_order.order_notifications.count }.by(1)

          notification = sl_order.order_notifications.last
          expect(notification.message).to include(instrument.symbol)
          expect(notification.message).to include("manually")
        end
      end

      context "when telegram is disabled" do
        before { user.update!(telegram_notification_enabled: false) }

        it "does not send a notification" do
          expect {
            described_class.new.perform(sl_order.id)
          }.not_to change(OrderNotification, :count)
        end
      end
    end

    context "when telegram is enabled and placement succeeds" do
      before do
        user.update!(telegram_notification_enabled: true, telegram_chat_id: "123456789")
        allow(Orders::PlaceService).to receive(:call)
      end

      it "sends a residual placed notification" do
        expect {
          described_class.new.perform(sl_order.id)
        }.to change(OrderNotification, :count).by(1)

        notification = OrderNotification.last
        expect(notification.message).to include(instrument.symbol)
        expect(notification.message).to include("7/10")
      end
    end
  end
end
