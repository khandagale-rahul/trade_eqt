require "rails_helper"
require "sidekiq/testing"

RSpec.describe Orders::CancelOrphanedSlJob, type: :job do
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
    create(:order, :cancelled,
           user: user,
           api_configuration: api_config,
           strategy: strategy,
           strategies_execution: execution,
           instrument: instrument,
           transaction_type: "buy",
           quantity: 100,
           filled_quantity: 50)
  end
  let!(:sl_order) do
    create(:order, :placed,
           user: user,
           api_configuration: api_config,
           strategy: strategy,
           strategies_execution: execution,
           instrument: instrument,
           transaction_type: "sell",
           order_type: "sl_m",
           trigger_price: 196.0,
           stop_loss: true,
           parent_order: entry_order)
  end

  describe "#perform" do
    it "can be enqueued" do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear
        expect { described_class.perform_async(1) }.to change(described_class.jobs, :size).by(1)
      end
    end

    context "when entry is cancelled with partial fill and live strategy with SL enabled" do
      it "cancels placed SL orders via CancelService" do
        expect(Orders::CancelService).to receive(:call).with(order: sl_order)
        described_class.new.perform(entry_order.id)
      end

      it "cancels pending SL orders directly without calling CancelService" do
        sl_order.update_columns(status: "pending", broker_order_id: nil)

        expect(Orders::CancelService).not_to receive(:call)

        described_class.new.perform(entry_order.id)

        expect(sl_order.reload.status).to eq("cancelled")
      end

      it "cancels open SL orders via CancelService" do
        sl_order.update_columns(status: "open")

        expect(Orders::CancelService).to receive(:call).with(order: sl_order)
        described_class.new.perform(entry_order.id)
      end

      it "cancels trigger_pending SL orders via CancelService" do
        sl_order.update_columns(status: "trigger_pending")

        expect(Orders::CancelService).to receive(:call).with(order: sl_order)
        described_class.new.perform(entry_order.id)
      end

      it "sends success notification when telegram is enabled" do
        user.update!(telegram_notification_enabled: true, telegram_chat_id: "123456789")
        allow(Orders::CancelService).to receive(:call)

        expect {
          described_class.new.perform(entry_order.id)
        }.to change { sl_order.order_notifications.count }.by(1)

        notification = sl_order.order_notifications.last
        expect(notification.message).to include(instrument.symbol)
        expect(notification.message).to include("50/100")
      end

      it "does not send notification when telegram is disabled" do
        user.update!(telegram_notification_enabled: false)
        allow(Orders::CancelService).to receive(:call)

        expect {
          described_class.new.perform(entry_order.id)
        }.not_to change(OrderNotification, :count)
      end
    end

    context "when entry is cancelled with no fill (filled_quantity = 0)" do
      before { entry_order.update_columns(filled_quantity: 0) }

      it "does not cancel any SL orders" do
        expect(Orders::CancelService).not_to receive(:call)
        described_class.new.perform(entry_order.id)
      end
    end

    context "when strategy is simulation mode" do
      let(:strategy) do
        create(:strategy, :custom, :simulation,
               user: user,
               api_configuration: api_config,
               position_type: :long,
               stop_loss_enabled: true,
               stop_loss_percentage: 2.0)
      end

      it "cancels SL orders locally without calling CancelService" do
        expect(Orders::CancelService).not_to receive(:call)
        described_class.new.perform(entry_order.id)
        expect(sl_order.reload.status).to eq("cancelled")
      end

      it "sends a notification when telegram is enabled" do
        user.update!(telegram_notification_enabled: true, telegram_chat_id: "123456789")

        expect {
          described_class.new.perform(entry_order.id)
        }.to change { sl_order.order_notifications.count }.by(1)
      end
    end

    context "when strategy has stop_loss disabled" do
      let(:strategy) do
        create(:strategy, :custom, :live,
               user: user,
               api_configuration: api_config,
               position_type: :long,
               stop_loss_enabled: false)
      end

      it "does not cancel any SL orders" do
        expect(Orders::CancelService).not_to receive(:call)
        described_class.new.perform(entry_order.id)
      end
    end

    context "when entry is not cancelled (still open)" do
      before { entry_order.update_columns(status: "open") }

      it "does not cancel any SL orders" do
        expect(Orders::CancelService).not_to receive(:call)
        described_class.new.perform(entry_order.id)
      end
    end

    context "when no active SL orders exist" do
      before { sl_order.update_columns(status: "completed") }

      it "does nothing" do
        expect(Orders::CancelService).not_to receive(:call)
        described_class.new.perform(entry_order.id)
      end
    end

    context "when CancelService raises CancellationError" do
      before do
        allow(Orders::CancelService).to receive(:call)
          .and_raise(Orders::CancelService::CancellationError, "already triggered")
      end

      it "does not re-raise the error" do
        expect { described_class.new.perform(entry_order.id) }.not_to raise_error
      end

      it "captures exception via Sentry" do
        expect(Sentry).to receive(:capture_exception)
        described_class.new.perform(entry_order.id)
      end

      it "sends failure notification when telegram is enabled" do
        user.update!(telegram_notification_enabled: true, telegram_chat_id: "123456789")

        expect {
          described_class.new.perform(entry_order.id)
        }.to change { sl_order.order_notifications.count }.by(1)

        notification = sl_order.order_notifications.last
        expect(notification.message).to include("Please cancel manually")
      end
    end

    context "when entry order is not found" do
      it "does not raise an error" do
        expect { described_class.new.perform(999999) }.not_to raise_error
      end
    end
  end
end
