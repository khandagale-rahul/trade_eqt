require "rails_helper"
require "sidekiq/testing"

RSpec.describe Orders::Simulation::CheckSlTriggersJob, type: :job do
  let(:user) { create(:user, telegram_notification_enabled: false) }
  let(:api_config) { create(:api_configuration, :authorized, user: user) }
  let(:instrument) { create(:instrument, :tradeable) }

  let(:strategy) do
    create(:strategy, :custom, :simulation,
           user: user,
           api_configuration: api_config,
           position_type: :long,
           stop_loss_enabled: true,
           stop_loss_percentage: 2.0)
  end
  let(:execution) { create(:strategies_execution, strategy: strategy) }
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

  def set_ltp(instrument_id, price)
    TradeEqt.redis.setex("ltp:#{instrument_id}", 60, price.to_s)
  end

  after { TradeEqt.redis.del("ltp:#{instrument.id}") }

  describe "#perform" do
    it "can be enqueued" do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear
        Sidekiq.redis { |conn| conn.flushdb }
        expect { described_class.perform_async }.to change(described_class.jobs, :size).by(1)
      end
    end

    context "when LTP crosses the trigger price (long position, LTP <= trigger)" do
      before { set_ltp(instrument.id, 195.0) }

      it "sets SL order status to completed" do
        described_class.new.perform
        expect(sl_order.reload.status).to eq("completed")
      end

      it "sets average_price to the LTP at trigger" do
        described_class.new.perform
        expect(sl_order.reload.average_price).to eq(195.0)
      end

      it "sets filled_quantity equal to quantity" do
        described_class.new.perform
        expect(sl_order.reload.filled_quantity).to eq(sl_order.quantity)
      end

      it "sets status_changed_at" do
        freeze_time do
          described_class.new.perform
          expect(sl_order.reload.status_changed_at).to be_within(1.second).of(Time.current)
        end
      end
    end

    context "when LTP is exactly at the trigger price (long position)" do
      before { set_ltp(instrument.id, 196.0) }

      it "triggers the SL (ltp <= trigger)" do
        described_class.new.perform
        expect(sl_order.reload.status).to eq("completed")
      end
    end

    context "when LTP is above the trigger price (long position, no trigger)" do
      before { set_ltp(instrument.id, 200.0) }

      it "does not trigger the SL" do
        described_class.new.perform
        expect(sl_order.reload.status).to eq("trigger_pending")
      end
    end

    context "short position SL" do
      let(:short_strategy) do
        create(:strategy, :custom, :simulation,
               user: user,
               api_configuration: api_config,
               position_type: :short,
               stop_loss_enabled: true,
               stop_loss_percentage: 2.0)
      end
      let(:short_execution) { create(:strategies_execution, strategy: short_strategy) }
      let(:short_entry_order) do
        create(:order, :completed,
               user: user,
               api_configuration: api_config,
               strategy: short_strategy,
               strategies_execution: short_execution,
               instrument: instrument,
               transaction_type: "sell",
               quantity: 5,
               filled_quantity: 5,
               average_price: 200.0)
      end
      let!(:short_sl_order) do
        create(:order,
               user: user,
               api_configuration: api_config,
               strategy: short_strategy,
               strategies_execution: short_execution,
               instrument: instrument,
               transaction_type: "buy",
               order_type: "sl_m",
               trigger_price: 204.0,
               stop_loss: true,
               status: "trigger_pending",
               quantity: 5,
               filled_quantity: 0,
               parent_order: short_entry_order)
      end

      # Deactivate the outer long sl_order so only the short one is processed
      before { sl_order.update!(status: "completed") }

      context "when LTP crosses trigger upward (short, LTP >= trigger)" do
        before { set_ltp(instrument.id, 205.0) }

        it "triggers the SL" do
          described_class.new.perform
          expect(short_sl_order.reload.status).to eq("completed")
        end

        it "sets average_price to LTP" do
          described_class.new.perform
          expect(short_sl_order.reload.average_price).to eq(205.0)
        end
      end

      context "when LTP is below trigger (short, no trigger)" do
        before { set_ltp(instrument.id, 200.0) }

        it "does not trigger the SL" do
          described_class.new.perform
          expect(short_sl_order.reload.status).to eq("trigger_pending")
        end
      end
    end

    context "when LTP is not available in Redis" do
      it "skips the order" do
        described_class.new.perform
        expect(sl_order.reload.status).to eq("trigger_pending")
      end
    end

    context "when strategy is live (not simulation)" do
      before do
        strategy.update_columns(status: :live)
        set_ltp(instrument.id, 195.0)
      end

      it "does not process live strategy SL orders" do
        described_class.new.perform
        expect(sl_order.reload.status).to eq("trigger_pending")
      end
    end

    context "when strategy has stop_loss_enabled false" do
      before do
        strategy.update_columns(stop_loss_enabled: false)
        set_ltp(instrument.id, 195.0)
      end

      it "does not process the SL order" do
        described_class.new.perform
        expect(sl_order.reload.status).to eq("trigger_pending")
      end
    end

    context "when SL order is already completed" do
      before do
        sl_order.update_columns(status: "completed")
        set_ltp(instrument.id, 195.0)
      end

      it "does not re-process completed orders" do
        expect { described_class.new.perform }.not_to change { sl_order.reload.attributes }
      end
    end

    context "when user has Telegram notifications enabled" do
      before do
        user.update!(telegram_notification_enabled: true, telegram_chat_id: "123456789")
        set_ltp(instrument.id, 195.0)
      end

      it "creates a notification when SL triggers" do
        expect {
          described_class.new.perform
        }.to change { sl_order.order_notifications.count }.by(1)
      end

      it "includes the instrument symbol in the notification" do
        described_class.new.perform
        message = sl_order.order_notifications.last.message
        expect(message).to include(instrument.symbol)
        expect(message).to include("195.0")
        expect(message).to include("196.0")
      end
    end

    context "when Telegram notifications are disabled" do
      before do
        user.update!(telegram_notification_enabled: false)
        set_ltp(instrument.id, 195.0)
      end

      it "does not create a notification" do
        expect {
          described_class.new.perform
        }.not_to change(OrderNotification, :count)
      end
    end

    context "when multiple simulation SL orders exist" do
      let(:instrument2) { create(:instrument, :tradeable) }
      let(:entry_order2) do
        create(:order, :completed,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument2,
               transaction_type: "buy",
               quantity: 3,
               filled_quantity: 3,
               average_price: 300.0)
      end
      let!(:sl_order2) do
        create(:order,
               user: user,
               api_configuration: api_config,
               strategy: strategy,
               strategies_execution: execution,
               instrument: instrument2,
               transaction_type: "sell",
               order_type: "sl_m",
               trigger_price: 290.0,
               stop_loss: true,
               status: "trigger_pending",
               quantity: 3,
               filled_quantity: 0,
               parent_order: entry_order2)
      end

      after { TradeEqt.redis.del("ltp:#{instrument2.id}") }

      before do
        set_ltp(instrument.id, 195.0)   # triggers sl_order (long, 195 <= 196)
        set_ltp(instrument2.id, 295.0)  # does not trigger sl_order2 (long, 295 > 290)
      end

      it "only triggers the SL orders whose trigger is crossed" do
        described_class.new.perform
        expect(sl_order.reload.status).to eq("completed")
        expect(sl_order2.reload.status).to eq("trigger_pending")
      end
    end
  end
end
