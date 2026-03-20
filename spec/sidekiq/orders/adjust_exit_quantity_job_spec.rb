require "rails_helper"
require "sidekiq/testing"

RSpec.describe Orders::AdjustExitQuantityJob, type: :job do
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
           quantity: 10,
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

    context "when order is not found" do
      it "does not raise an error" do
        expect { described_class.new.perform(999999) }.not_to raise_error
      end
    end

    context "when entry order is cancelled" do
      let(:cancelled_entry) do
        create(:order, :cancelled,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument,
               transaction_type: "buy",
               quantity: 10,
               filled_quantity: 5,
               average_price: 200.0)
      end

      it "skips processing — CancelOrphanedSlJob owns this case" do
        expect(Orders::StopLossOrderCreator).not_to receive(:call)
        described_class.new.perform(cancelled_entry.id)
      end
    end

    context "when order is an exit order (has parent)" do
      let(:exit_order) do
        create(:order, :open, :sell,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument,
               parent_order: entry_order,
               quantity: 10,
               filled_quantity: 5)
      end

      it "skips processing" do
        expect(Orders::StopLossOrderCreator).not_to receive(:call)
        described_class.new.perform(exit_order.id)
      end
    end

    context "when filled_quantity is zero" do
      let(:entry_order) do
        create(:order, :placed,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument,
               transaction_type: "buy",
               quantity: 10,
               filled_quantity: 0)
      end

      it "skips processing" do
        expect(Orders::StopLossOrderCreator).not_to receive(:call)
        described_class.new.perform(entry_order.id)
      end
    end

    context "when strategy is inactive (stop_loss_active? is false)" do
      let(:inactive_strategy) do
        create(:strategy, :custom, :live,
               user: user,
               api_configuration: api_config,
               stop_loss_enabled: true,
               stop_loss_percentage: 2.0).tap { |s| s.update_columns(status: :inactive) }
      end
      let(:inactive_execution) { create(:strategies_execution, strategy: inactive_strategy) }
      let(:inactive_order) do
        create(:order, :open,
               user: user,
               api_configuration: api_config,
               strategy: inactive_strategy,
               strategies_execution: inactive_execution,
               instrument: instrument,
               transaction_type: "buy",
               quantity: 10,
               filled_quantity: 5,
               average_price: 200.0)
      end

      it "skips processing" do
        expect(Orders::StopLossOrderCreator).not_to receive(:call)
        described_class.new.perform(inactive_order.id)
      end
    end

    context "when strategy is simulation with stop_loss enabled" do
      let(:sim_strategy) do
        create(:strategy, :custom, :simulation,
               user: user,
               api_configuration: api_config,
               position_type: :long,
               stop_loss_enabled: true,
               stop_loss_percentage: 2.0)
      end
      let(:sim_execution) { create(:strategies_execution, strategy: sim_strategy) }
      let(:sim_entry_order) do
        create(:order, :open,
               user: user,
               api_configuration: api_config,
               strategy: sim_strategy,
               strategies_execution: sim_execution,
               instrument: instrument,
               transaction_type: "buy",
               quantity: 10,
               filled_quantity: 5,
               average_price: 200.0)
      end

      it "creates an SL order without calling PlaceService" do
        expect(Orders::PlaceService).not_to receive(:call)
        described_class.new.perform(sim_entry_order.id)
      end

      it "sets SL order status to trigger_pending" do
        described_class.new.perform(sim_entry_order.id)

        sl_order = sim_entry_order.strategies_execution
                     .exit_orders.where(stop_loss: true).first
        expect(sl_order).to be_present
        expect(sl_order.status).to eq("trigger_pending")
      end

      context "when simulation strategy has trailing SL enabled" do
        let(:sim_strategy) do
          create(:strategy, :custom, :simulation, :with_trailing_sl,
                 user: user, api_configuration: api_config, position_type: :long)
        end

        it "seeds the trailing HWM in Redis after SL creation" do
          described_class.new.perform(sim_entry_order.id)

          sl_order = sim_entry_order.strategies_execution
                       .exit_orders.where(stop_loss: true).first
          expect(sl_order).to be_present

          hwm = TradeEqt.redis.get(Orders::StopLoss::Hwm::KEY.(sl_order.id))
          expect(hwm).to eq("200.0")
        end
      end

      context "when an active SL order exists in trigger_pending state (simulation)" do
        let!(:sim_sl_order) do
          create(:order,
                 user: user,
                 api_configuration: api_config,
                 strategy: sim_strategy,
                 strategies_execution: sim_execution,
                 instrument: instrument,
                 transaction_type: "sell",
                 order_type: "sl_m",
                 trigger_price: 196.0,
                 stop_loss: true,
                 status: "trigger_pending",
                 quantity: 5,
                 filled_quantity: 0,
                 parent_order: sim_entry_order)
        end

        it "updates SL quantity locally without calling ModifyService" do
          sim_entry_order.update!(filled_quantity: 8)
          expect(Orders::ModifyService).not_to receive(:call)
          described_class.new.perform(sim_entry_order.id)
          expect(sim_sl_order.reload.quantity).to eq(8)
        end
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
        create(:order, :open,
               user: user,
               api_configuration: api_config,
               strategy: no_sl_strategy,
               strategies_execution: no_sl_execution,
               instrument: instrument,
               transaction_type: "buy",
               quantity: 10,
               filled_quantity: 5,
               average_price: 200.0)
      end

      it "skips processing" do
        expect(Orders::StopLossOrderCreator).not_to receive(:call)
        described_class.new.perform(no_sl_order.id)
      end
    end

    context "when a completed exit already exists" do
      before do
        entry_order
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
        described_class.new.perform(entry_order.id)
      end
    end

    context "when no active SL order exists (first partial fill)" do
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

      context "when strategy has trailing SL enabled" do
        let(:trailing_strategy) do
          create(:strategy, :custom, :live, :with_trailing_sl,
                 user: user, api_configuration: api_config, position_type: :long)
        end
        let(:trailing_execution) { create(:strategies_execution, strategy: trailing_strategy) }
        let(:trailing_entry_order) do
          create(:order, :open,
                 user: user,
                 api_configuration: api_config,
                 strategy: trailing_strategy,
                 strategies_execution: trailing_execution,
                 instrument: instrument,
                 transaction_type: "buy",
                 quantity: 10,
                 filled_quantity: 5,
                 average_price: 200.0)
        end

        it "seeds the trailing HWM in Redis after SL placement" do
          described_class.new.perform(trailing_entry_order.id)

          sl_order = trailing_entry_order.strategies_execution
                       .exit_orders
                       .where(stop_loss: true)
                       .first
          expect(sl_order).to be_present

          hwm = TradeEqt.redis.get(Orders::StopLoss::Hwm::KEY.(sl_order.id))
          expect(hwm).to eq("200.0")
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

    context "when SL was created by a concurrent job with stale filled_quantity" do
      before do
        entry_order.update!(filled_quantity: 10)
        allow(Orders::PlaceService).to receive(:call)
      end

      it "adjusts the SL quantity after finding the concurrently-created SL" do
        # Simulate: StopLossOrderCreator returns nil because a concurrent job already created the SL
        sl_order = create(:order,
                          user: user,
                          api_configuration: api_config,
                          strategy: strategy,
                          strategies_execution: execution,
                          instrument: instrument,
                          transaction_type: "sell",
                          order_type: "sl_m",
                          trigger_price: 196.0,
                          stop_loss: true,
                          status: "pending",
                          quantity: 5,
                          filled_quantity: 0,
                          parent_order: entry_order)

        allow(Orders::StopLossOrderCreator).to receive(:call).and_return(nil)

        described_class.new.perform(entry_order.id)

        expect(sl_order.reload.quantity).to eq(10)
      end
    end

    context "when an active SL order exists in pending state" do
      let!(:sl_order) do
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
               status: "pending",
               quantity: 5,
               filled_quantity: 0,
               parent_order: entry_order)
      end

      it "does not call StopLossOrderCreator" do
        expect(Orders::StopLossOrderCreator).not_to receive(:call)
        entry_order.update!(filled_quantity: 8)
        described_class.new.perform(entry_order.id)
      end

      it "updates SL quantity locally when it has changed" do
        entry_order.update!(filled_quantity: 8)
        described_class.new.perform(entry_order.id)
        expect(sl_order.reload.quantity).to eq(8)
      end

      it "skips update when SL quantity already matches" do
        expect(sl_order).not_to receive(:update!)
        described_class.new.perform(entry_order.id)
      end
    end

    context "when an active SL order exists in open state" do
      let!(:sl_order) do
        create(:order, :open,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument,
               transaction_type: "sell",
               order_type: "sl_m",
               trigger_price: 196.0,
               stop_loss: true,
               quantity: 5,
               filled_quantity: 0,
               parent_order: entry_order)
      end

      it "calls ModifyService with updated quantity" do
        entry_order.update!(filled_quantity: 8)
        expect(Orders::ModifyService).to receive(:call).with(order: sl_order, params: { quantity: 8 })
        described_class.new.perform(entry_order.id)
      end

      context "when ModifyService raises ModificationError" do
        before do
          entry_order.update!(filled_quantity: 8)
          allow(Orders::ModifyService).to receive(:call)
            .and_raise(Orders::ModifyService::ModificationError, "Modification failed")
        end

        it "does not re-raise the error" do
          expect { described_class.new.perform(entry_order.id) }.not_to raise_error
        end

        it "captures exception via Sentry" do
          expect(Sentry).to receive(:capture_exception)
          described_class.new.perform(entry_order.id)
        end

        it "sends a notification when telegram is enabled" do
          user.update!(telegram_notification_enabled: true, telegram_chat_id: "123456789")

          expect {
            described_class.new.perform(entry_order.id)
          }.to change { sl_order.order_notifications.count }.by(1)

          notification = sl_order.order_notifications.last
          expect(notification.message).to include(instrument.symbol)
          expect(notification.message).to include("verify your position")
        end

        it "does not send a notification when telegram is disabled" do
          user.update!(telegram_notification_enabled: false)

          expect {
            described_class.new.perform(entry_order.id)
          }.not_to change(OrderNotification, :count)
        end
      end
    end

    context "when an active SL order exists in trigger_pending state" do
      let!(:sl_order) do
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
               status: "trigger_pending",
               quantity: 5,
               filled_quantity: 0,
               parent_order: entry_order)
      end

      it "calls ModifyService with updated quantity" do
        entry_order.update!(filled_quantity: 8)
        expect(Orders::ModifyService).to receive(:call).with(order: sl_order, params: { quantity: 8 })
        described_class.new.perform(entry_order.id)
      end
    end

    context "when an active SL order exists in placed state" do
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
               quantity: 5,
               filled_quantity: 0,
               parent_order: entry_order)
      end

      it "skips adjustment (placed is transient)" do
        entry_order.update!(filled_quantity: 8)
        expect(Orders::ModifyService).not_to receive(:call)
        expect(sl_order).not_to receive(:update!)
        described_class.new.perform(entry_order.id)
      end
    end
  end
end
