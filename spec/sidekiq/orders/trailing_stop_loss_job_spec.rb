require "rails_helper"
require "sidekiq/testing"

RSpec.describe Orders::TrailingStopLossJob, type: :job do
  let(:user) { create(:user, telegram_notification_enabled: false) }
  let(:api_config) { create(:api_configuration, :authorized, user: user) }
  let(:instrument) { create(:instrument, :tradeable, tick_size: 0.05) }

  let(:strategy) do
    create(:strategy, :custom, :live, :with_trailing_sl,
           user: user,
           api_configuration: api_config,
           position_type: :long,
           trail_percentage: 1.0)
  end

  let(:execution) { create(:strategies_execution, strategy: strategy) }

  let(:entry_order) do
    create(:order, :open,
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
           status: "open",
           quantity: 5,
           filled_quantity: 0,
           parent_order: entry_order)
  end

  def set_ltp(instrument_id, price)
    TradeEqt.redis.setex("ltp:#{instrument_id}", 60, price.to_s)
  end

  def set_hwm(order_id, price)
    TradeEqt.redis.setex(Orders::StopLoss::Hwm::KEY.(order_id),
                         Orders::StopLoss::Hwm::TTL, price.to_s)
  end

  def get_hwm(order_id)
    TradeEqt.redis.get(Orders::StopLoss::Hwm::KEY.(order_id))&.to_f
  end

  after do
    TradeEqt.redis.del("ltp:#{instrument.id}")
    TradeEqt.redis.del(Orders::StopLoss::Hwm::KEY.(sl_order.id))
  end

  describe "#perform" do
    it "can be enqueued" do
      Sidekiq::Testing.fake! do
        described_class.jobs.clear
        Sidekiq.redis { |conn| conn.flushdb }

        expect { described_class.perform_async }.to change(described_class.jobs, :size).by(1)
      end
    end

    context "when LTP makes a new high (long position)" do
      before do
        set_ltp(instrument.id, 210.0)
        set_hwm(sl_order.id, 200.0)
      end

      it "updates the HWM to the new high" do
        allow(Orders::ModifyService).to receive(:call)
        described_class.new.perform
        expect(get_hwm(sl_order.id)).to eq(210.0)
      end

      it "calls ModifyService with the new trigger price" do
        # New trigger = 210 * (1 - 1/100) = 207.9, round down to nearest 0.05 = 207.9
        expect(Orders::ModifyService).to receive(:call)
          .with(order: sl_order, params: { trigger_price: 207.9 })
        described_class.new.perform
      end
    end

    context "when LTP drops below HWM (long position)" do
      before do
        set_ltp(instrument.id, 195.0)
        set_hwm(sl_order.id, 210.0)
      end

      it "does NOT move the SL downward" do
        # Current trigger = 196.0, new would be 210 * 0.99 = 207.9 > 196, so it should trail up
        # But if ltp < hwm, hwm stays at 210, new trigger = 207.9 > 196 => trail happens
        # To test "no backward movement": ltp=195, hwm=200, trigger=196, new_trigger=198 => trail
        # Let's set a scenario where new_trigger < current_trigger
        set_hwm(sl_order.id, 196.0)  # hwm = 196, new_trigger = 196 * 0.99 = 194.04 < 196 (current)
        allow(Orders::ModifyService).to receive(:call)
        described_class.new.perform
        expect(Orders::ModifyService).not_to have_received(:call)
      end

      it "does not update the HWM below its current value" do
        set_hwm(sl_order.id, 210.0)
        allow(Orders::ModifyService).to receive(:call)
        described_class.new.perform
        # HWM should remain at 210 (max of 210, 195)
        expect(get_hwm(sl_order.id)).to eq(210.0)
      end
    end

    context "when SL would not advance (new level below current trigger)" do
      before do
        # HWM 196, trail 1% => new_trigger = 194.04, current trigger = 196 => no movement
        set_ltp(instrument.id, 196.0)
        set_hwm(sl_order.id, 196.0)
      end

      it "does not call ModifyService" do
        expect(Orders::ModifyService).not_to receive(:call)
        described_class.new.perform
      end
    end

    context "when HWM key is missing in Redis (seed from avg_price)" do
      before do
        set_ltp(instrument.id, 205.0)
        # No HWM set — should be seeded from avg_price = 200
      end

      it "seeds HWM from entry order avg_price" do
        allow(Orders::ModifyService).to receive(:call)
        described_class.new.perform
        # After run, HWM should be max(200, 205) = 205
        expect(get_hwm(sl_order.id)).to eq(205.0)
      end

      it "trails SL based on seeded HWM" do
        # new_trigger = 205 * (1 - 1/100) = 202.94999... → ceil to nearest 0.05 = 202.95
        expect(Orders::ModifyService).to receive(:call)
          .with(order: sl_order, params: { trigger_price: 202.95 })
        described_class.new.perform
      end
    end

    context "when LTP is not available in Redis" do
      before do
        # no LTP set
      end

      it "skips the order" do
        expect(Orders::ModifyService).not_to receive(:call)
        described_class.new.perform
      end
    end

    context "when SL order is in placed status (not modifiable)" do
      before do
        sl_order.update!(status: "placed")
        set_ltp(instrument.id, 210.0)
        set_hwm(sl_order.id, 200.0)
      end

      it "skips the order (not in active_sl_orders query)" do
        expect(Orders::ModifyService).not_to receive(:call)
        described_class.new.perform
      end
    end

    context "when SL order is in pending status" do
      before do
        sl_order.update!(status: "pending")
        set_ltp(instrument.id, 210.0)
        set_hwm(sl_order.id, 200.0)
      end

      it "skips the order (not in active_sl_orders query)" do
        expect(Orders::ModifyService).not_to receive(:call)
        described_class.new.perform
      end
    end

    context "when strategy is inactive" do
      before do
        strategy.update_columns(status: :inactive)
        set_ltp(instrument.id, 210.0)
        set_hwm(sl_order.id, 200.0)
      end

      it "skips orders for inactive strategies" do
        expect(Orders::ModifyService).not_to receive(:call)
        described_class.new.perform
      end
    end

    context "when strategy is simulation with trailing SL" do
      # Deactivate the outer live sl_order so only simulation one is processed
      before { sl_order.update!(status: "completed") }

      let(:sim_strategy) do
        create(:strategy, :custom, :simulation, :with_trailing_sl,
               user: user,
               api_configuration: api_config,
               position_type: :long,
               trail_percentage: 1.0)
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
               quantity: 5,
               filled_quantity: 5,
               average_price: 200.0)
      end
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

      after do
        TradeEqt.redis.del("ltp:#{instrument.id}")
        TradeEqt.redis.del(Orders::StopLoss::Hwm::KEY.(sim_sl_order.id))
      end

      before do
        set_ltp(instrument.id, 210.0)
        set_hwm(sim_sl_order.id, 200.0)
      end

      it "does not call ModifyService (no broker)" do
        expect(Orders::ModifyService).not_to receive(:call)
        described_class.new.perform
      end

      it "updates trigger_price locally in the DB" do
        # new_trigger = 210 * (1 - 1/100) = 207.9
        described_class.new.perform
        expect(sim_sl_order.reload.trigger_price).to eq(207.9)
      end

      it "updates the HWM in Redis" do
        described_class.new.perform
        expect(get_hwm(sim_sl_order.id)).to eq(210.0)
      end

      context "when modify_count has reached the broker limit" do
        before { sim_sl_order.update!(modify_count: Orders::Adapters::Base::MAX_MODIFICATIONS) }

        it "still trails (modify limit does not apply to simulation)" do
          described_class.new.perform
          expect(sim_sl_order.reload.trigger_price).to eq(207.9)
        end

        it "does not call ModifyService" do
          expect(Orders::ModifyService).not_to receive(:call)
          described_class.new.perform
        end
      end
    end

    context "when trail_step_percentage is set" do
      before do
        strategy.update!(trail_step_percentage: 2.0)  # 2% step required
        set_hwm(sl_order.id, 200.0)
      end

      context "when LTP move is below step threshold" do
        before { set_ltp(instrument.id, 201.5) }  # 0.75% move < 2%

        it "does not call ModifyService" do
          expect(Orders::ModifyService).not_to receive(:call)
          described_class.new.perform
        end

        it "does not update HWM" do
          described_class.new.perform
          expect(get_hwm(sl_order.id)).to eq(200.0)
        end
      end

      context "when LTP move meets step threshold" do
        before { set_ltp(instrument.id, 205.0) }  # 2.5% move >= 2%

        it "calls ModifyService" do
          expect(Orders::ModifyService).to receive(:call)
          described_class.new.perform
        end

        it "updates HWM to new high" do
          allow(Orders::ModifyService).to receive(:call)
          described_class.new.perform
          expect(get_hwm(sl_order.id)).to eq(205.0)
        end
      end

      context "when trail_step_percentage is nil (no throttle)" do
        before do
          strategy.update!(trail_step_percentage: nil)
          set_ltp(instrument.id, 201.0)  # tiny move
        end

        it "calls ModifyService even for a small move" do
          expect(Orders::ModifyService).to receive(:call)
          described_class.new.perform
        end
      end
    end

    context "when trailing_sl_enabled is false" do
      before do
        strategy.update!(trailing_sl_enabled: false, trail_percentage: nil)
        set_ltp(instrument.id, 210.0)
        set_hwm(sl_order.id, 200.0)
      end

      it "does not trail orders for strategies without trailing SL" do
        expect(Orders::ModifyService).not_to receive(:call)
        described_class.new.perform
      end
    end

    context "when ModifyService raises ModificationError" do
      before do
        set_ltp(instrument.id, 210.0)
        set_hwm(sl_order.id, 200.0)
        allow(Orders::ModifyService).to receive(:call)
          .and_raise(Orders::ModifyService::ModificationError, "broker error")
      end

      it "does not raise — continues to next order" do
        expect { described_class.new.perform }.not_to raise_error
      end

      it "captures the exception via Sentry" do
        expect(Sentry).to receive(:capture_exception)
        described_class.new.perform
      end
    end

    context "short position" do
      # Deactivate the outer long sl_order so the job only processes the short one
      before { sl_order.update!(status: "completed") }

      let(:short_strategy) do
        create(:strategy, :custom, :live, :with_trailing_sl,
               user: user,
               api_configuration: api_config,
               position_type: :short,
               trail_percentage: 1.0)
      end
      let(:short_execution) { create(:strategies_execution, strategy: short_strategy) }
      let(:short_entry_order) do
        create(:order, :open,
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
               status: "open",
               quantity: 5,
               filled_quantity: 0,
               parent_order: short_entry_order)
      end

      after do
        TradeEqt.redis.del("ltp:#{instrument.id}")
        TradeEqt.redis.del(Orders::StopLoss::Hwm::KEY.(short_sl_order.id))
      end

      context "when LTP makes a new low (short position)" do
        before do
          set_ltp(instrument.id, 195.0)
          set_hwm(short_sl_order.id, 200.0)
        end

        it "updates the HWM to the new low" do
          allow(Orders::ModifyService).to receive(:call)
          described_class.new.perform
          expect(TradeEqt.redis.get("trailing_sl:hwm:#{short_sl_order.id}").to_f).to eq(195.0)
        end

        it "calls ModifyService with trigger trailed downward" do
          # 195 * 1.01 = 196.95 → already on tick boundary → floor to nearest 0.05 = 196.95
          expect(Orders::ModifyService).to receive(:call)
            .with(order: short_sl_order, params: { trigger_price: 196.95 })
          described_class.new.perform
        end
      end

      context "when SL is already at the trailing level (no improvement to trail)" do
        # HWM = 198, trail 1% → raw_trigger = 199.98 → floor to nearest 0.05 = 199.95.
        # current_trigger is already at 199.95, so no improvement possible.
        before do
          short_sl_order.update!(trigger_price: 199.95)
          set_ltp(instrument.id, 205.0)
          set_hwm(short_sl_order.id, 198.0)
        end

        it "does not call ModifyService when new trigger equals current trigger" do
          expect(Orders::ModifyService).not_to receive(:call)
          described_class.new.perform
        end
      end
    end

    context "when sl_order has reached the modification limit" do
      before do
        sl_order.update!(modify_count: Orders::Adapters::ZerodhaAdapter::MAX_MODIFICATIONS)
        set_ltp(instrument.id, 210.0)
        set_hwm(sl_order.id, 200.0)
      end

      after do
        TradeEqt.redis.del("trailing_sl:limit_notified:#{sl_order.id}")
      end

      it "skips the order without calling ModifyService" do
        expect(Orders::ModifyService).not_to receive(:call)
        described_class.new.perform
      end

      it "sends a notification the first time the limit is reached" do
        user.update!(telegram_notification_enabled: true, telegram_chat_id: "123456789")
        expect {
          described_class.new.perform
        }.to change { sl_order.order_notifications.count }.by(1)
      end

      it "sends the notification only once (Redis flag prevents repeat)" do
        user.update!(telegram_notification_enabled: true, telegram_chat_id: "123456789")
        described_class.new.perform
        expect {
          described_class.new.perform
        }.not_to change { sl_order.order_notifications.count }
      end

      it "does not send notification when Telegram is disabled" do
        # user has telegram_notification_enabled: false (default in let)
        expect {
          described_class.new.perform
        }.not_to change { sl_order.order_notifications.count }
      end
    end

    context "when user has Telegram notifications enabled" do
      before do
        user.update!(telegram_notification_enabled: true, telegram_chat_id: "123456789")
        set_ltp(instrument.id, 210.0)
        set_hwm(sl_order.id, 200.0)
        allow(Orders::ModifyService).to receive(:call)
      end

      it "creates a notification on successful trail" do
        expect {
          described_class.new.perform
        }.to change { sl_order.order_notifications.count }.by(1)
      end

      it "includes the instrument symbol in the notification" do
        described_class.new.perform
        message = sl_order.order_notifications.last.message
        expect(message).to include(instrument.symbol)
      end
    end
  end
end
